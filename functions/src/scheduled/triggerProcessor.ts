/**
 * Scheduled trigger processor
 * Runs every minute to check and execute experience triggers
 */

import * as admin from "firebase-admin";
import { FieldValue } from "firebase-admin/firestore";
import {
  FirestoreUser,
  FirestoreExperience,
  FirestoreUserResult,
  TriggerContext,
} from "../models/types";
import { triggerEngine } from "../services/triggerEngine";
import { contextResolver } from "../services/contextResolver";
import { anthropicService } from "../services/anthropic";
import { pushService } from "../services/pushService";
import { searchImage } from "../services/imageSearch";

// Get Firestore instance lazily (after Firebase is initialized)
const getDb = () => admin.firestore();

interface UserExperienceState {
  lastRunTime?: FirebaseFirestore.Timestamp;
}

/**
 * Main processor function - called by the scheduled Cloud Function
 */
export async function processAllTriggers(): Promise<void> {
  console.log("Starting trigger processing v2...");

  const startTime = Date.now();

  try {
    // Get all users with enabled experiences
    const usersSnapshot = await getDb().collection("users").get();

    if (usersSnapshot.empty) {
      console.log("No users found");
      return;
    }

    // Get all experience definitions
    const experiencesSnapshot = await getDb().collection("experiences").get();
    const experiencesMap = new Map<string, FirestoreExperience>();

    experiencesSnapshot.forEach((doc) => {
      experiencesMap.set(doc.id, doc.data() as FirestoreExperience);
    });

    // Process each user
    const processPromises: Promise<void>[] = [];

    usersSnapshot.forEach((userDoc) => {
      const user = userDoc.data() as FirestoreUser;
      processPromises.push(
        processUserTriggers(userDoc.id, user, experiencesMap)
      );
    });

    await Promise.all(processPromises);

    const elapsed = Date.now() - startTime;
    console.log(`Trigger processing completed in ${elapsed}ms`);
  } catch (error) {
    console.error("Error in trigger processing:", error);
    throw error;
  }
}

/**
 * Process triggers for a single user
 */
async function processUserTriggers(
  userId: string,
  user: FirestoreUser,
  experiencesMap: Map<string, FirestoreExperience>
): Promise<void> {
  console.log(`Processing user ${userId}, enabledExperienceIds: ${JSON.stringify(user.enabledExperienceIds)}`);

  if (!user.enabledExperienceIds || user.enabledExperienceIds.length === 0) {
    console.log(`User ${userId} has no enabled experiences, skipping`);
    return;
  }

  const currentTime = new Date();
  const triggeredExperiences: string[] = [];

  // Resolve shared user context once (detects location changes, fetches weather)
  const allDeps = new Set<"location" | "weather" | "time">();
  for (const experienceId of user.enabledExperienceIds) {
    const experience = experiencesMap.get(experienceId);
    if (experience?.contextDependencies) {
      for (const dep of experience.contextDependencies) {
        allDeps.add(dep as "location" | "weather" | "time");
      }
    }
  }
  const resolvedCtx = await contextResolver.resolve(
    userId,
    Array.from(allDeps),
    user.timezone || "UTC"
  );

  for (const experienceId of user.enabledExperienceIds) {
    const experience = experiencesMap.get(experienceId);
    if (!experience) {
      console.warn(`Experience not found: ${experienceId}`);
      continue;
    }

    try {
      // Get user's state for this experience (last run time, etc.)
      const stateDoc = await getDb()
        .collection("users")
        .doc(userId)
        .collection("experienceStates")
        .doc(experienceId)
        .get();

      const state = stateDoc.exists
        ? (stateDoc.data() as UserExperienceState)
        : undefined;

      // Build trigger context
      const context: TriggerContext = {
        currentTime,
        lastRunTime: state?.lastRunTime?.toDate(),
        locationChanged: resolvedCtx.locationChanged,
        weatherData: resolvedCtx.weather
          ? {
              condition: resolvedCtx.weather.description,
              temperature: resolvedCtx.weather.temperature,
              humidity: resolvedCtx.weather.humidity,
            }
          : undefined,
      };

      // Check if trigger condition is met
      if (triggerEngine.shouldTrigger(experience.triggerConfig, context)) {
        console.log(
          `Trigger condition met for user ${userId}, experience ${experienceId}`
        );

        // Execute the experience
        await executeExperience(userId, user, experience);
        triggeredExperiences.push(experienceId);

        // Update last run time
        await getDb()
          .collection("users")
          .doc(userId)
          .collection("experienceStates")
          .doc(experienceId)
          .set(
            {
              lastRunTime: FieldValue.serverTimestamp(),
            },
            { merge: true }
          );
      }
    } catch (error) {
      console.error(
        `Error processing experience ${experienceId} for user ${userId}:`,
        error
      );
      // Continue with other experiences
    }
  }

  // Send silent push if any experiences were triggered
  if (triggeredExperiences.length > 0 && user.fcmToken) {
    try {
      // Send push for the first triggered experience (or could batch)
      await pushService.sendSilentPush(user.fcmToken, triggeredExperiences[0]);
    } catch (error) {
      console.error(`Error sending push to user ${userId}:`, error);
    }
  }
}

/**
 * Execute an experience - call AI and store result with processing state visibility
 */
async function executeExperience(
  userId: string,
  user: FirestoreUser,
  experience: FirestoreExperience
): Promise<void> {
  console.log(`Executing experience: ${experience.title} for user: ${userId}`);

  const resultRef = getDb()
    .collection("userResults")
    .doc(userId)
    .collection("latest")
    .doc(experience.experienceId);

  try {
    // Set processing state BEFORE calling AI (for real-time UI visibility)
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

    console.log(`Processing state set for experience: ${experience.title}`);

    // Call Anthropic API (returns structured JSON via tool use)
    const result = await anthropicService.createTriggeredCompletion(
      experience.prompt,
      {
        triggerType: experience.triggerConfig.type,
        currentTime: new Date(),
        additionalContext: {
          timezone: user.timezone || "UTC",
        },
        widgetType: experience.outputSpec?.widget,
      }
    );

    // Parse AI emoji from the structured JSON response
    let outputEmoji: string | undefined;
    try {
      const parsed = JSON.parse(result) as { emoji?: string; message?: string };
      outputEmoji = parsed.emoji;
    } catch {
      // result is plain text — no emoji to extract
    }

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

    // Store the completed result
    const userResult: FirestoreUserResult = {
      experienceId: experience.experienceId,
      experienceTitle: experience.title,
      experienceEmoji: experience.emoji,
      result: resolvedResult,
      outputEmoji,
      generatedAt: admin.firestore.Timestamp.now(),
      triggerType: experience.triggerConfig.type,
      processingState: "completed",
    };

    await resultRef.set(userResult);

    console.log(
      `Result stored for experience: ${experience.title}, user: ${userId}`
    );
  } catch (error) {
    // Store error state so UI can show failure
    await resultRef.set(
      {
        processingState: "failed",
        error: error instanceof Error ? error.message : "Unknown error",
      },
      { merge: true }
    );

    console.error(
      `Error executing experience ${experience.experienceId}:`,
      error
    );
    throw error;
  }
}
