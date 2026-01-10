/**
 * Firebase Cloud Functions entry point
 */

import * as admin from "firebase-admin";
import { onSchedule } from "firebase-functions/v2/scheduler";
import { onCall, HttpsError } from "firebase-functions/v2/https";
import { processAllTriggers } from "./scheduled/triggerProcessor";
import {
  FirestoreUser,
  FirestoreExperience,
  TriggerConfig,
} from "./models/types";
import { FieldValue } from "firebase-admin/firestore";

// Initialize Firebase Admin
admin.initializeApp();

const db = admin.firestore();

/**
 * Scheduled function - runs every minute to process triggers
 */
export const processTriggers = onSchedule(
  {
    schedule: "every 1 minutes",
    timeZone: "UTC",
    retryCount: 0, // Don't retry on failure to avoid duplicate runs
  },
  async () => {
    await processAllTriggers();
  }
);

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

  if (!userId || !Array.isArray(enabledExperienceIds)) {
    throw new HttpsError(
      "invalid-argument",
      "userId and enabledExperienceIds array are required"
    );
  }

  try {
    await db.collection("users").doc(userId).update({
      enabledExperienceIds,
      updatedAt: FieldValue.serverTimestamp(),
    });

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
