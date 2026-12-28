/**
 * Scheduled trigger processor
 * Checks weather and location experiences, which depend on real-world
 * conditions. Interval experiences are scheduled through Cloud Tasks instead.
 */

import * as admin from "firebase-admin";
import { FieldValue } from "firebase-admin/firestore";
import {
  ContextDependency,
  FirestoreExperience,
  FirestoreUser,
  TriggerContext,
} from "../models/types";
import { triggerEngine } from "../services/triggerEngine";
import { contextResolver } from "../services/contextResolver";

// Get Firestore instance lazily (after Firebase is initialized)
const getDb = () => admin.firestore();

// Don't repeat the same condition-based experience more often than this
const COOLDOWN_MS = 4 * 60 * 60 * 1000;
// Firestore's limit for array-contains-any
const MAX_IDS_PER_QUERY = 30;

interface UserExperienceState {
  lastRunTime?: FirebaseFirestore.Timestamp;
  lastWeatherCondition?: string;
}

type RunExperience = (userId: string, experienceId: string) => Promise<void>;

export async function processConditionTriggers(run: RunExperience): Promise<void> {
  const configDoc = await getDb().collection("config").doc("global").get();
  if (configDoc.data()?.experiencesEnabled === false) {
    console.log("Experiences globally disabled, skipping condition triggers");
    return;
  }

  // Key by lowercase ID; seeded (lowercase) documents win over older copies
  const experiences = new Map<string, FirestoreExperience>();
  const snapshot = await getDb().collection("experiences").get();
  snapshot.forEach((doc) => {
    const key = doc.id.toLowerCase();
    if (doc.id === key || !experiences.has(key)) {
      experiences.set(key, doc.data() as FirestoreExperience);
    }
  });
  for (const [key, experience] of experiences) {
    const type = experience.triggerConfig?.type;
    if (type !== "weather" && type !== "location_change") experiences.delete(key);
  }
  if (experiences.size === 0) return;

  // iOS stores uppercase IDs, so look for both spellings
  const ids = [...experiences.keys()].flatMap((id) => [id, id.toUpperCase()]);
  const users = new Map<string, FirestoreUser>();
  for (let i = 0; i < ids.length; i += MAX_IDS_PER_QUERY) {
    const matches = await getDb()
      .collection("users")
      .where("enabledExperienceIds", "array-contains-any", ids.slice(i, i + MAX_IDS_PER_QUERY))
      .get();
    matches.forEach((doc) => users.set(doc.id, doc.data() as FirestoreUser));
  }

  for (const [userId, user] of users) {
    if (user.isPaused) continue;
    try {
      await processUser(userId, user, experiences, run);
    } catch (error) {
      console.error(`Error processing triggers for user ${userId}:`, error);
    }
  }
}

async function processUser(
  userId: string,
  user: FirestoreUser,
  experiences: Map<string, FirestoreExperience>,
  run: RunExperience
): Promise<void> {
  const enabled = user.enabledExperienceIds.filter((id) => experiences.has(id.toLowerCase()));
  const types = new Set(enabled.map((id) => experiences.get(id.toLowerCase())!.triggerConfig.type));

  const deps: ContextDependency[] = ["location"];
  if (types.has("weather")) deps.push("weather");
  const resolved = await contextResolver.resolve(userId, deps, user.timezone || "UTC", {
    detectLocationChange: types.has("location_change"),
  });

  for (const experienceId of enabled) {
    const { triggerConfig } = experiences.get(experienceId.toLowerCase())!;
    try {
      const stateRef = getDb()
        .collection("users")
        .doc(userId)
        .collection("experienceStates")
        .doc(experienceId);
      const state = (await stateRef.get()).data() as UserExperienceState | undefined;

      const lastRun = state?.lastRunTime?.toDate();
      if (lastRun && Date.now() - lastRun.getTime() < COOLDOWN_MS) continue;

      const context: TriggerContext = {
        currentTime: new Date(),
        lastRunTime: lastRun,
        locationChanged: resolved.locationChanged,
        previousWeatherCondition: state?.lastWeatherCondition,
        weatherData: resolved.weather && {
          condition: resolved.weather.description,
          temperature: resolved.weather.temperature,
          humidity: resolved.weather.humidity,
        },
      };
      const shouldRun = triggerEngine.shouldTrigger(triggerConfig, context);

      // Saved before running, so a failing run isn't retried every few minutes
      const update: Record<string, unknown> = {};
      if (triggerConfig.type === "weather" && resolved.weather) {
        update.lastWeatherCondition = resolved.weather.description;
      }
      if (shouldRun) update.lastRunTime = FieldValue.serverTimestamp();
      if (Object.keys(update).length > 0) await stateRef.set(update, { merge: true });

      if (shouldRun) await run(userId, experienceId);
    } catch (error) {
      console.error(`Error processing experience ${experienceId} for user ${userId}:`, error);
    }
  }
}
