/**
 * Firebase Cloud Functions entry point
 */

import * as admin from "firebase-admin";
import { onCall, onRequest, HttpsError } from "firebase-functions/v2/https";
import {
  FirestoreUser,
  FirestoreExperience,
  TriggerConfig,
} from "./models/types";
import { FieldValue } from "firebase-admin/firestore";
import {
  scheduleExperienceTask,
  cancelExperienceTask,
} from "./services/taskScheduler";
import { anthropicService } from "./services/anthropic";
import { pushService } from "./services/pushService";

// Initialize Firebase Admin with explicit credential
admin.initializeApp({
  credential: admin.credential.applicationDefault(),
  projectId: "proactivity-9c675",
});

const db = admin.firestore();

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
  outputSpec?: {
    style: string;
    includeImages?: boolean;
  };
}>(async (request) => {
  const {
    experienceId,
    title,
    description,
    emoji,
    prompt,
    triggerConfig,
    outputSpec,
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
      outputSpec: outputSpec || { style: "basic" },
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
 * HTTP endpoint - Called by Cloud Tasks to execute an experience trigger
 * This is the heart of the scheduling system
 */
export const executeExperienceTrigger = onRequest(async (req, res) => {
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

    console.log(`Executing experience trigger: ${experienceId} for user: ${userId}`);

    // Get user data
    const userDoc = await db.collection("users").doc(userId).get();
    if (!userDoc.exists) {
      console.log(`User ${userId} not found`);
      res.status(404).send("User not found");
      return;
    }
    const user = userDoc.data() as FirestoreUser;

    // Check if experience is still enabled
    if (!user.enabledExperienceIds?.includes(experienceId)) {
      console.log(`Experience ${experienceId} is no longer enabled for user ${userId}`);
      // Clean up the scheduled task reference
      await db
        .collection("users")
        .doc(userId)
        .collection("scheduledTasks")
        .doc(experienceId)
        .delete();
      res.status(200).send("Experience no longer enabled, task cancelled");
      return;
    }

    // Get experience data
    const experienceDoc = await db.collection("experiences").doc(experienceId).get();
    if (!experienceDoc.exists) {
      console.log(`Experience ${experienceId} not found`);
      res.status(404).send("Experience not found");
      return;
    }
    const experience = experienceDoc.data() as FirestoreExperience;

    // Execute the experience
    const resultRef = db
      .collection("userResults")
      .doc(userId)
      .collection("latest")
      .doc(experienceId);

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

    // Call Anthropic API
    const result = await anthropicService.createTriggeredCompletion(
      experience.prompt,
      {
        triggerType: experience.triggerConfig.type,
        currentTime: new Date(),
        additionalContext: {
          timezone: user.timezone || "UTC",
        },
      }
    );

    // Store the completed result
    await resultRef.set({
      experienceId: experience.experienceId,
      experienceTitle: experience.title,
      experienceEmoji: experience.emoji,
      result,
      generatedAt: admin.firestore.Timestamp.now(),
      triggerType: experience.triggerConfig.type,
      processingState: "completed",
    });

    console.log(`Experience ${experienceId} executed successfully for user ${userId}`);

    // Send push notification
    if (user.fcmToken) {
      try {
        await pushService.sendSilentPush(user.fcmToken, experienceId);
      } catch (pushError) {
        console.error(`Error sending push to user ${userId}:`, pushError);
      }
    }

    // Schedule the next execution if it's an interval trigger
    if (experience.triggerConfig.type === "interval" && experience.triggerConfig.intervalMinutes) {
      await scheduleExperienceTask({
        userId,
        experienceId,
        intervalMinutes: experience.triggerConfig.intervalMinutes,
      });
      console.log(`Scheduled next execution in ${experience.triggerConfig.intervalMinutes} minutes`);
    }

    res.status(200).send("Experience executed successfully");
  } catch (error) {
    console.error("Error executing experience trigger:", error);
    res.status(500).send("Internal server error");
  }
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
