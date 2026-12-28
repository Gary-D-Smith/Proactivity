/**
 * Firebase Cloud Functions entry point
 */

import * as admin from "firebase-admin";
import { onCall, onRequest, HttpsError } from "firebase-functions/v2/https";
import { onSchedule } from "firebase-functions/v2/scheduler";
import {
  FirestoreUser,
  FirestoreUserResult,
  SuggestionEntry,
  ContextDependency,
} from "./models/types";
import { FieldValue } from "firebase-admin/firestore";
import {
  scheduleExperienceTask,
  rescheduleExperienceTask,
  cancelExperienceTask,
  getServiceAccountEmail,
  getServiceUrl,
} from "./services/taskScheduler";
import { anthropicService, anthropicApiKey } from "./services/anthropic";
import { pushService } from "./services/pushService";
import { contextResolver } from "./services/contextResolver";
import { findPlace, searchImage, unsplashKey, placesApiKey } from "./services/imageSearch";
import { getExperience } from "./services/experienceStore";
import { processConditionTriggers } from "./scheduled/triggerProcessor";
import { requireUid, isFromCloudTasks } from "./utils/auth";

// Initialize Firebase Admin with explicit credential
admin.initializeApp({
  credential: admin.credential.applicationDefault(),
  projectId: "proactivity-9c675",
});

const db = admin.firestore();

// Everything needed to run an experience. Web searches can take a few minutes.
const RUN_OPTIONS = {
  secrets: [anthropicApiKey, unsplashKey, placesApiKey],
  timeoutSeconds: 300,
};

function extractSuggestionValue(resultJson: string, widget?: string): string | null {
  try {
    const parsed = JSON.parse(resultJson) as Record<string, unknown>;
    if (widget === "map")   return (parsed.placeName as string) ?? null;
    if (widget === "photo") return (parsed.imageQuery as string) ?? null;
    const msg = parsed.message as string | undefined;
    return msg ? msg.slice(0, 60) : null;
  } catch { return null; }
}

interface ExecuteExperienceOptions {
  sendPush: boolean;
  skipEnabledCheck?: boolean;
}

async function executeExperienceForUser(
  userId: string,
  experienceId: string,
  options: ExecuteExperienceOptions
): Promise<void> {
  console.log(`Executing experience trigger: ${experienceId} for user: ${userId}`);

  // Check global kill-switch
  const configDoc = await db.collection("config").doc("global").get();
  const experiencesEnabled = configDoc.exists ? configDoc.data()?.experiencesEnabled !== false : true;
  if (!experiencesEnabled) {
    console.log(`Experiences globally disabled, skipping execution for ${experienceId}`);
    // Leave the last result alone: giving it a new timestamp would make the app
    // show an old result as if it had just been generated.
    throw new HttpsError("failed-precondition", "Experiences are paused right now (◞‸◟)");
  }

  // Get user data
  const userDoc = await db.collection("users").doc(userId).get();
  if (!userDoc.exists) {
    throw new HttpsError("not-found", "User not found");
  }
  const user = userDoc.data() as FirestoreUser;

  // Check if experience is still enabled (skip for explicit user-triggered runs)
  if (!options.skipEnabledCheck && !user.enabledExperienceIds?.includes(experienceId)) {
    throw new HttpsError("failed-precondition", "Experience is not enabled");
  }

  // Get experience data
  const experience = await getExperience(experienceId);
  if (!experience) {
    throw new HttpsError("not-found", "Experience not found");
  }

  const resultRef = db
    .collection("userResults")
    .doc(userId)
    .collection("latest")
    .doc(experienceId);

  // Read existing suggestion history before setting processing state
  const existingDoc = await resultRef.get();
  const existingData = existingDoc.data() as FirestoreUserResult | undefined;
  const recentSuggestions: SuggestionEntry[] = existingData?.recentSuggestions ?? [];

  // Set processing state
  await resultRef.set(
    {
      experienceId: experience.experienceId,
      experienceTitle: experience.title,
      experienceEmoji: experience.emoji,
      processingState: "processing",
      processingStartedAt: FieldValue.serverTimestamp(),
      triggerType: experience.triggerConfig.type,
    },
    { merge: true }
  );

  try {
    // Resolve context based on experience's dependencies
    const contextDeps = (experience.contextDependencies || []) as ContextDependency[];
    const resolvedContext = await contextResolver.resolve(
      userId,
      contextDeps,
      user.timezone || "UTC"
    );

    // Call Anthropic API with resolved context
    const result = await anthropicService.createTriggeredCompletion(
      experience.prompt,
      {
        triggerType: experience.triggerConfig.type,
        currentTime: new Date(),
        additionalContext: {
          timezone: user.timezone || "UTC",
        },
        resolvedContext,
        widgetType: experience.outputSpec?.widget,
        needsWebSearch: experience.needsWebSearch,
        outputLength: experience.outputLength,
        recentSuggestions,
      }
    );

    // For photo widgets: resolve imageQuery → imageUrl (Places first, Unsplash fallback)
    // For map widgets: add the place's Google Maps photo, address and distance
    let resolvedResult = result;
    const widget = experience.outputSpec?.widget;
    if (widget === "photo" || widget === "map") {
      try {
        const parsed = JSON.parse(result) as { imageQuery?: string; imageUrl?: string; placeName?: string; placePhotoUrl?: string };
        if (widget === "photo" && parsed.imageQuery && !parsed.imageUrl) {
          const imageUrl = await searchImage(parsed.imageQuery, userId);
          if (imageUrl) resolvedResult = JSON.stringify({ ...parsed, imageUrl });
        } else if (widget === "map" && parsed.placeName && !parsed.placePhotoUrl) {
          const place = await findPlace(parsed.placeName, userId, resolvedContext.location);
          resolvedResult = JSON.stringify({ ...parsed, ...place });
        }
      } catch {
        // Non-fatal — result stays as-is
      }
    }

    // Build updated suggestion history (cap at 10)
    const MAX_SUGGESTIONS = 10;
    const newValue = extractSuggestionValue(resolvedResult, experience.outputSpec?.widget);
    const updatedSuggestions: SuggestionEntry[] = newValue
      ? [...recentSuggestions, { value: newValue, generatedAt: admin.firestore.Timestamp.now() }].slice(-MAX_SUGGESTIONS)
      : recentSuggestions;

    // Store completed result
    await resultRef.set(
      {
        experienceId: experience.experienceId,
        experienceTitle: experience.title,
        experienceEmoji: experience.emoji,
        result: resolvedResult,
        generatedAt: admin.firestore.Timestamp.now(),
        triggerType: experience.triggerConfig.type,
        processingState: "completed",
        error: FieldValue.delete(),
        recentSuggestions: updatedSuggestions,
      },
      { merge: true }
    );

    // Send push notification
    if (options.sendPush && user.fcmToken) {
      try {
        await pushService.sendSilentPush(user.fcmToken, experienceId);
      } catch (pushError) {
        console.error(`Error sending push to user ${userId}:`, pushError);
      }
    }
  } catch (error) {
    const errorMessage =
      error instanceof Error ? error.message : "Unknown execution error";
    await resultRef.set(
      {
        processingState: "failed",
        error: errorMessage,
        generatedAt: admin.firestore.Timestamp.now(),
      },
      { merge: true }
    );
    throw error;
  }
}

/**
 * Restart interval schedules that have stopped. A healthy schedule always has
 * its next run recorded, so a missing or long-overdue one needs a new task.
 */
async function restoreSchedules(userId: string, user: FirestoreUser): Promise<void> {
  const OVERDUE_MS = 15 * 60 * 1000;
  for (const experienceId of user.enabledExperienceIds ?? []) {
    try {
      const experience = await getExperience(experienceId);
      if (experience?.triggerConfig.type !== "interval") continue;
      const taskDoc = await db
        .collection("users")
        .doc(userId)
        .collection("scheduledTasks")
        .doc(experienceId)
        .get();
      const scheduledFor = taskDoc.data()?.scheduledFor?.toDate?.() as Date | undefined;
      if (scheduledFor && Date.now() - scheduledFor.getTime() < OVERDUE_MS) continue;
      await rescheduleExperienceTask({
        userId,
        experienceId,
        intervalMinutes: experience.triggerConfig.intervalMinutes,
      });
      console.log(`Restored schedule for ${experienceId}, user ${userId}`);
    } catch (error) {
      console.error(`Could not restore schedule for ${experienceId}:`, error);
    }
  }
}

/**
 * Callable function - register user and FCM token
 */
export const registerUser = onCall<{
  userId: string;
  fcmToken: string;
  timezone?: string;
}>(async (request) => {
  const userId = requireUid(request);
  const { fcmToken, timezone } = request.data;

  if (!fcmToken) {
    throw new HttpsError(
      "invalid-argument",
      "fcmToken is required"
    );
  }

  try {
    const userRef = db.collection("users").doc(userId);
    const userDoc = await userRef.get();

    if (userDoc.exists) {
      // Update existing user
      await userRef.update({
        fcmToken,
        timezone: timezone || "UTC",
        updatedAt: FieldValue.serverTimestamp(),
      });
      await restoreSchedules(userId, userDoc.data() as FirestoreUser);
    } else {
      // Create new user
      const newUser: Omit<FirestoreUser, "createdAt" | "updatedAt"> & {
        createdAt: FieldValue;
        updatedAt: FieldValue;
      } = {
        userId,
        fcmToken,
        enabledExperienceIds: [],
        timezone: timezone || "UTC",
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      };
      await userRef.set(newUser, { merge: true });
    }

    return { success: true };
  } catch (error) {
    console.error("Error registering user:", error);
    throw new HttpsError("internal", "Failed to register user");
  }
});

/**
 * Callable function - kept so older app versions, which call this before
 * enabling an experience, keep working. Experience definitions are shared by
 * everyone, so the app can no longer change them; use seedExperiences.js.
 */
export const syncExperience = onCall<{
  experienceId: string;
}>(async (request) => {
  requireUid(request);
  const { experienceId } = request.data;
  if (typeof experienceId !== "string" || !experienceId) {
    throw new HttpsError("invalid-argument", "experienceId is required");
  }
  if (!(await getExperience(experienceId))) {
    throw new HttpsError("not-found", "Experience not found");
  }
  return { success: true };
});

/**
 * Callable function - update user's enabled experiences
 */
export const updateEnabledExperiences = onCall<{
  userId: string;
  enabledExperienceIds: string[];
}>(async (request) => {
  const userId = requireUid(request);
  const { enabledExperienceIds } = request.data;

  console.log(`updateEnabledExperiences called for user: ${userId}`);
  console.log(`New enabledExperienceIds: ${JSON.stringify(enabledExperienceIds)}`);

  if (
    !Array.isArray(enabledExperienceIds) ||
    !enabledExperienceIds.every((id) => typeof id === "string")
  ) {
    throw new HttpsError(
      "invalid-argument",
      "enabledExperienceIds must be an array of strings"
    );
  }

  try {
    // Use set with merge to create document if it doesn't exist
    await db.collection("users").doc(userId).set({
      userId,
      enabledExperienceIds,
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });

    console.log(`Successfully updated enabledExperienceIds for user ${userId}`);
    return { success: true };
  } catch (error) {
    console.error("Error updating enabled experiences:", error);
    throw new HttpsError("internal", "Failed to update enabled experiences");
  }
});

/**
 * Callable function - get latest results for a user
 */
export const getLatestResults = onCall<{
  userId: string;
}>(async (request) => {
  const userId = requireUid(request);

  try {
    const resultsSnapshot = await db
      .collection("userResults")
      .doc(userId)
      .collection("latest")
      .get();

    const results: Record<string, unknown>[] = [];
    resultsSnapshot.forEach((doc) => {
      const data = doc.data();
      results.push({
        ...data,
        generatedAt: data.generatedAt?.toDate?.()?.toISOString() || null,
      });
    });

    return { results };
  } catch (error) {
    console.error("Error getting latest results:", error);
    throw new HttpsError("internal", "Failed to get latest results");
  }
});

/**
 * Callable function - update user's latest context (location, etc.)
 * Called by iOS app when device context changes.
 */
export const updateUserContext = onCall<{
  userId: string;
  location?: {
    latitude: number;
    longitude: number;
    placeName?: string;
  };
}>(async (request) => {
  const userId = requireUid(request);
  const { location } = request.data;

  if (!location) {
    throw new HttpsError("invalid-argument", "location is required");
  }

  const { latitude, longitude } = location;
  if (
    typeof latitude !== "number" ||
    typeof longitude !== "number" ||
    latitude < -90 ||
    latitude > 90 ||
    longitude < -180 ||
    longitude > 180
  ) {
    throw new HttpsError(
      "invalid-argument",
      "location.latitude/longitude are invalid"
    );
  }

  const placeName =
    typeof location.placeName === "string"
      ? location.placeName.replace(/\s+/g, " ").trim().slice(0, 100)
      : "";

  try {
    await db
      .collection("users")
      .doc(userId)
      .collection("context")
      .doc("latest")
      .set(
        {
          location: {
            latitude,
            longitude,
            // Merging would otherwise keep the last city next to new coordinates
            placeName: placeName || FieldValue.delete(),
            updatedAt: FieldValue.serverTimestamp(),
          },
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true }
      );

    return { success: true };
  } catch (error) {
    console.error("Error updating user context:", error);
    throw new HttpsError("internal", "Failed to update user context");
  }
});

/**
 * HTTP endpoint - Called by Cloud Tasks to execute an experience trigger
 * This is the heart of the scheduling system
 */
export const executeExperienceTrigger = onRequest(RUN_OPTIONS, async (req, res) => {
  if (req.method !== "POST") {
    res.status(405).send("Method not allowed");
    return;
  }

  try {
    if (!(await isFromCloudTasks(req, getServiceUrl(), await getServiceAccountEmail()))) {
      res.status(403).send("Forbidden");
      return;
    }

    const { userId, experienceId } = req.body;
    if (!userId || !experienceId) {
      res.status(400).send("userId and experienceId are required");
      return;
    }

    // Only the most recently scheduled task may run. This drops retries of a run
    // that already started, duplicate schedules, and cancelled ones.
    const taskRef = db
      .collection("users")
      .doc(userId)
      .collection("scheduledTasks")
      .doc(experienceId);
    const storedTaskId = (await taskRef.get()).data()?.taskName?.split("/").pop();
    if (!storedTaskId || storedTaskId !== req.header("x-cloudtasks-taskname")) {
      res.status(200).send("Task is no longer current");
      return;
    }

    const user = (await db.collection("users").doc(userId).get()).data() as
      | FirestoreUser
      | undefined;
    const experience = await getExperience(experienceId);
    if (
      !user?.enabledExperienceIds?.includes(experienceId) ||
      experience?.triggerConfig.type !== "interval"
    ) {
      await taskRef.delete();
      res.status(200).send("Experience no longer enabled, task cancelled");
      return;
    }

    // Schedule the next run first, so a failed, paused or timed-out run
    // never ends the schedule.
    await scheduleExperienceTask({
      userId,
      experienceId,
      intervalMinutes: experience.triggerConfig.intervalMinutes,
    });

    if (user.isPaused) {
      res.status(200).send("User has paused experiences");
      return;
    }

    try {
      await executeExperienceForUser(userId, experienceId, { sendPush: true });
    } catch (error) {
      // Already recorded on the result; the next scheduled run will try again
      console.error("Scheduled run failed:", error);
    }
    res.status(200).send("Experience processed");
  } catch (error) {
    console.error("Error executing experience trigger:", error);
    res.status(500).send("Internal server error");
  }
});

/**
 * Checks weather and location experiences every 15 minutes
 */
export const checkConditionTriggers = onSchedule(
  { ...RUN_OPTIONS, schedule: "every 15 minutes", timeoutSeconds: 540, maxInstances: 1 },
  async () => {
    await processConditionTriggers((userId, experienceId) =>
      executeExperienceForUser(userId, experienceId, { sendPush: true })
    );
  }
);

/**
 * Callable function - Run an enabled experience immediately
 * Called from iOS when user taps "Run now" on scheduled experiences.
 */
export const runExperienceNow = onCall<{
  userId: string;
  experienceId: string;
}>(RUN_OPTIONS, async (request) => {
  const userId = requireUid(request);
  const { experienceId } = request.data;

  if (!experienceId) {
    throw new HttpsError(
      "invalid-argument",
      "experienceId is required"
    );
  }

  await executeExperienceForUser(userId, experienceId, {
    sendPush: true,
    skipEnabledCheck: true,
  });

  return { success: true };
});

/**
 * Callable function - Schedule an experience trigger
 * Called from iOS when user enables an experience
 */
export const scheduleExperienceTrigger = onCall<{
  userId: string;
  experienceId: string;
  intervalMinutes: number;
}>(async (request) => {
  const userId = requireUid(request);
  const { experienceId } = request.data;

  if (!experienceId) {
    throw new HttpsError("invalid-argument", "experienceId is required");
  }

  // Use the experience's own interval rather than trusting the app's number
  const experience = await getExperience(experienceId);
  if (experience?.triggerConfig.type !== "interval") {
    throw new HttpsError("failed-precondition", "Experience does not run on an interval");
  }
  const { intervalMinutes } = experience.triggerConfig;

  console.log(`Scheduling experience ${experienceId} for user ${userId} every ${intervalMinutes} minutes`);

  try {
    const taskName = await rescheduleExperienceTask({
      userId,
      experienceId,
      intervalMinutes,
    });

    return { success: true, taskName };
  } catch (error) {
    console.error("Error scheduling experience trigger:", error);
    throw new HttpsError("internal", "Failed to schedule experience trigger");
  }
});

/**
 * Callable function - Refresh the image for an experience result
 * Called from iOS when a cached image download fails (e.g. expired by Storage lifecycle)
 */
export const refreshExperienceImage = onCall<{
  userId: string;
  experienceId: string;
}>({ secrets: [unsplashKey, placesApiKey] }, async (request) => {
  const userId = requireUid(request);
  const { experienceId } = request.data;
  if (!experienceId) {
    throw new HttpsError("invalid-argument", "experienceId is required");
  }

  const resultRef = db
    .collection("userResults")
    .doc(userId)
    .collection("latest")
    .doc(experienceId);

  const doc = await resultRef.get();
  if (!doc.exists) throw new HttpsError("not-found", "Result not found");

  const data = doc.data() as { result?: string };
  if (!data.result) throw new HttpsError("failed-precondition", "No result to refresh image for");

  let parsed: Record<string, unknown>;
  try {
    parsed = JSON.parse(data.result) as Record<string, unknown>;
  } catch {
    throw new HttpsError("failed-precondition", "Result is not valid JSON");
  }

  let newImagePath: string | null = null;
  const updatedResult: Record<string, unknown> = { ...parsed };

  if (typeof parsed.placeName === "string" && parsed.placeName) {
    newImagePath = (await findPlace(parsed.placeName, userId)).placePhotoUrl ?? null;
    if (newImagePath) updatedResult.placePhotoUrl = newImagePath;
  } else if (typeof parsed.imageQuery === "string" && parsed.imageQuery) {
    newImagePath = await searchImage(parsed.imageQuery, userId);
    if (newImagePath) updatedResult.imageUrl = newImagePath;
  }

  if (newImagePath) {
    await resultRef.set({ result: JSON.stringify(updatedResult) }, { merge: true });
    console.log(`[RefreshImage] New image for ${experienceId}: ${newImagePath}`);
  }

  return { success: !!newImagePath, imagePath: newImagePath ?? null };
});

/**
 * Callable function - Toggle global kill-switch for all experience executions.
 * Only for accounts with the `admin` custom claim. The same switch is the
 * `experiencesEnabled` field of config/global in the Firebase console.
 */
export const setGlobalConfig = onCall<{
  experiencesEnabled: boolean;
}>(async (request) => {
  requireUid(request);
  if (request.auth?.token.admin !== true) {
    throw new HttpsError("permission-denied", "Admins only");
  }
  const { experiencesEnabled } = request.data;
  if (typeof experiencesEnabled !== "boolean") {
    throw new HttpsError("invalid-argument", "experiencesEnabled must be a boolean");
  }
  await db.collection("config").doc("global").set({ experiencesEnabled }, { merge: true });
  console.log(`Global config updated: experiencesEnabled=${experiencesEnabled}`);
  return { success: true, experiencesEnabled };
});

/**
 * Callable function - Cancel a scheduled experience trigger
 * Called from iOS when user disables an experience
 */
export const cancelExperienceTrigger = onCall<{
  userId: string;
  experienceId: string;
}>(async (request) => {
  const userId = requireUid(request);
  const { experienceId } = request.data;

  if (!experienceId) {
    throw new HttpsError(
      "invalid-argument",
      "experienceId is required"
    );
  }

  console.log(`Cancelling experience ${experienceId} for user ${userId}`);

  try {
    await cancelExperienceTask(userId, experienceId);
    return { success: true };
  } catch (error) {
    console.error("Error cancelling experience trigger:", error);
    throw new HttpsError("internal", "Failed to cancel experience trigger");
  }
});

/**
 * Callable function - permanently delete the caller's account and all their data
 */
export const deleteAccount = onCall({ timeoutSeconds: 120 }, async (request) => {
  const userId = requireUid(request);
  const userRef = db.collection("users").doc(userId);

  try {
    const tasks = await userRef.collection("scheduledTasks").get();
    for (const task of tasks.docs) {
      await cancelExperienceTask(userId, task.id);
    }

    await admin
      .storage()
      .bucket("proactivity-9c675.firebasestorage.app")
      .deleteFiles({ prefix: `experience-images/${userId}/` });
    await db.recursiveDelete(db.collection("userResults").doc(userId));
    await db.recursiveDelete(userRef);

    // Last, so the user can still sign in and retry if anything above fails
    await admin.auth().deleteUser(userId);
    return { success: true };
  } catch (error) {
    console.error(`Error deleting account ${userId}:`, error);
    throw new HttpsError("internal", "Failed to delete account");
  }
});
