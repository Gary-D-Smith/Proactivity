/**
 * Firebase Cloud Functions entry point
 */

import * as admin from "firebase-admin";
import { onCall, onRequest, HttpsError } from "firebase-functions/v2/https";
import {
  FirestoreUser,
  FirestoreExperience,
  FirestoreUserResult,
  SuggestionEntry,
  TriggerConfig,
  ContextDependency,
} from "./models/types";
import { FieldValue } from "firebase-admin/firestore";
import {
  scheduleExperienceTask,
  cancelExperienceTask,
} from "./services/taskScheduler";
import { anthropicService } from "./services/anthropic";
import { pushService } from "./services/pushService";
import { contextResolver } from "./services/contextResolver";
import { searchImage, unsplashKey, placesApiKey } from "./services/imageSearch";

// Initialize Firebase Admin with explicit credential
admin.initializeApp({
  credential: admin.credential.applicationDefault(),
  projectId: "proactivity-9c675",
});

const db = admin.firestore();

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
  rescheduleInterval: boolean;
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
    // Ensure the result doc is not left in a processing state so the app stops loading
    const resultRef = db.collection("userResults").doc(userId).collection("latest").doc(experienceId);
    await resultRef.set({ processingState: "completed" }, { merge: true });
    return;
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
  const experienceDoc = await db.collection("experiences").doc(experienceId).get();
  if (!experienceDoc.exists) {
    throw new HttpsError("not-found", "Experience not found");
  }
  const experience = experienceDoc.data() as FirestoreExperience;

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
    // For map widgets: fetch a venue photo (Places only) and inject as placePhotoUrl
    let resolvedResult = result;
    const widget = experience.outputSpec?.widget;
    if (widget === "photo" || widget === "map") {
      try {
        const parsed = JSON.parse(result) as { imageQuery?: string; imageUrl?: string; placeName?: string; placePhotoUrl?: string };
        if (widget === "photo" && parsed.imageQuery && !parsed.imageUrl) {
          const imageUrl = await searchImage(parsed.imageQuery, userId);
          if (imageUrl) resolvedResult = JSON.stringify({ ...parsed, imageUrl });
        } else if (widget === "map" && parsed.placeName && !parsed.placePhotoUrl) {
          const placePhotoUrl = await searchImage(parsed.placeName, userId);
          if (placePhotoUrl) resolvedResult = JSON.stringify({ ...parsed, placePhotoUrl });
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

    // Schedule next execution for interval triggers when invoked by scheduler
    if (
      options.rescheduleInterval &&
      experience.triggerConfig.type === "interval" &&
      experience.triggerConfig.intervalMinutes
    ) {
      await scheduleExperienceTask({
        userId,
        experienceId,
        intervalMinutes: experience.triggerConfig.intervalMinutes,
      });
      console.log(
        `Scheduled next execution in ${experience.triggerConfig.intervalMinutes} minutes`
      );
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
 * Callable function - register user and FCM token
 */
export const registerUser = onCall<{
  userId: string;
  fcmToken: string;
  timezone?: string;
}>(async (request) => {
  const { userId, fcmToken, timezone } = request.data;

  if (!userId || !fcmToken) {
    throw new HttpsError(
      "invalid-argument",
      "userId and fcmToken are required"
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
      await userRef.set(newUser);
    }

    return { success: true };
  } catch (error) {
    console.error("Error registering user:", error);
    throw new HttpsError("internal", "Failed to register user");
  }
});

/**
 * Callable function - sync experience from iOS app to Firestore
 */
export const syncExperience = onCall<{
  experienceId: string;
  title: string;
  description: string;
  emoji: string;
  prompt: string;
  triggerConfig: TriggerConfig;
  contextDependencies?: string[];
  needsWebSearch?: boolean;
  outputLength?: string;
  outputSpec?: {
    style: string;
    widget?: string;
    includeImages?: boolean;
  };
  sampleOutput?: string;
}>(async (request) => {
  const {
    experienceId,
    title,
    description,
    emoji,
    prompt,
    triggerConfig,
    contextDependencies,
    needsWebSearch,
    outputLength,
    outputSpec,
    sampleOutput,
  } = request.data;

  if (!experienceId || !title || !prompt || !triggerConfig) {
    throw new HttpsError(
      "invalid-argument",
      "experienceId, title, prompt, and triggerConfig are required"
    );
  }

  try {
    const experienceRef = db.collection("experiences").doc(experienceId);

    const experience: Omit<FirestoreExperience, "createdAt" | "updatedAt"> & {
      createdAt: FieldValue;
      updatedAt: FieldValue;
    } = {
      experienceId,
      title,
      description: description || "",
      emoji: emoji || "",
      prompt,
      triggerConfig,
      contextDependencies: (contextDependencies || []) as ContextDependency[],
      needsWebSearch: needsWebSearch ?? false,
      outputLength: outputLength ?? "medium",
      outputSpec: outputSpec || { style: "basic" },
      ...(sampleOutput !== undefined && { sampleOutput }),
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    };

    await experienceRef.set(experience, { merge: true });

    return { success: true };
  } catch (error) {
    console.error("Error syncing experience:", error);
    throw new HttpsError("internal", "Failed to sync experience");
  }
});

/**
 * Callable function - update user's enabled experiences
 */
export const updateEnabledExperiences = onCall<{
  userId: string;
  enabledExperienceIds: string[];
}>(async (request) => {
  const { userId, enabledExperienceIds } = request.data;

  console.log(`updateEnabledExperiences called for user: ${userId}`);
  console.log(`New enabledExperienceIds: ${JSON.stringify(enabledExperienceIds)}`);

  if (!userId || !Array.isArray(enabledExperienceIds)) {
    throw new HttpsError(
      "invalid-argument",
      "userId and enabledExperienceIds array are required"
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
  const { userId } = request.data;

  if (!userId) {
    throw new HttpsError("invalid-argument", "userId is required");
  }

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
  };
}>(async (request) => {
  const { userId, location } = request.data;

  if (!userId) {
    throw new HttpsError("invalid-argument", "userId is required");
  }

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
export const executeExperienceTrigger = onRequest({ secrets: [unsplashKey, placesApiKey] }, async (req, res) => {
  // Verify this is a POST request
  if (req.method !== "POST") {
    res.status(405).send("Method not allowed");
    return;
  }

  try {
    const { userId, experienceId } = req.body;

    if (!userId || !experienceId) {
      res.status(400).send("userId and experienceId are required");
      return;
    }

    await executeExperienceForUser(userId, experienceId, {
      rescheduleInterval: true,
      sendPush: true,
    });

    res.status(200).send("Experience executed successfully");
  } catch (error) {
    if (error instanceof HttpsError && error.code === "failed-precondition") {
      const { userId, experienceId } = req.body;
      // Experience is disabled; clean up any leftover scheduled task reference.
      await db
        .collection("users")
        .doc(userId)
        .collection("scheduledTasks")
        .doc(experienceId)
        .delete();
      res.status(200).send("Experience no longer enabled, task cancelled");
      return;
    }
    console.error("Error executing experience trigger:", error);
    res.status(500).send("Internal server error");
  }
});

/**
 * Callable function - Run an enabled experience immediately
 * Called from iOS when user taps "Run now" on scheduled experiences.
 */
export const runExperienceNow = onCall<{
  userId: string;
  experienceId: string;
}>({ secrets: [unsplashKey, placesApiKey] }, async (request) => {
  const { userId, experienceId } = request.data;

  if (!userId || !experienceId) {
    throw new HttpsError(
      "invalid-argument",
      "userId and experienceId are required"
    );
  }

  await executeExperienceForUser(userId, experienceId, {
    rescheduleInterval: false,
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
  const { userId, experienceId, intervalMinutes } = request.data;

  if (!userId || !experienceId || !intervalMinutes) {
    throw new HttpsError(
      "invalid-argument",
      "userId, experienceId, and intervalMinutes are required"
    );
  }

  console.log(`Scheduling experience ${experienceId} for user ${userId} every ${intervalMinutes} minutes`);

  try {
    const taskName = await scheduleExperienceTask({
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
  const { userId, experienceId } = request.data;
  if (!userId || !experienceId) {
    throw new HttpsError("invalid-argument", "userId and experienceId are required");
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
    newImagePath = await searchImage(parsed.placeName, userId);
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
 * Callable function - Toggle global kill-switch for all experience executions
 */
export const setGlobalConfig = onCall<{
  experiencesEnabled: boolean;
}>(async (request) => {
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
  const { userId, experienceId } = request.data;

  if (!userId || !experienceId) {
    throw new HttpsError(
      "invalid-argument",
      "userId and experienceId are required"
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
