/**
 * Context resolver - reads user context from Firestore and resolves
 * derived context (weather from location) based on experience's dependencies.
 */

import * as admin from "firebase-admin";
import {
  ContextDependency,
  ResolvedContext,
  UserContextDoc,
} from "../models/types";
import { weatherService } from "./weatherService";

const getDb = () => admin.firestore();

const STALENESS_THRESHOLD_MS = 2 * 60 * 60 * 1000; // 2 hours

export class ContextResolver {
  async resolve(
    userId: string,
    dependencies: ContextDependency[],
    timezone: string
  ): Promise<ResolvedContext> {
    const resolved: ResolvedContext = {};

    if (dependencies.length === 0) {
      return resolved;
    }

    // Check if we need location (directly or for weather derivation)
    const needsLocation =
      dependencies.includes("location") || dependencies.includes("weather");

    let userContext: UserContextDoc | undefined;

    if (needsLocation) {
      const contextDoc = await getDb()
        .collection("users")
        .doc(userId)
        .collection("context")
        .doc("latest")
        .get();

      if (contextDoc.exists) {
        userContext = contextDoc.data() as UserContextDoc;
      }
    }

    // Resolve location
    if (dependencies.includes("location") && userContext?.location) {
      const locationAge =
        Date.now() - userContext.location.updatedAt.toDate().getTime();
      const stale = locationAge > STALENESS_THRESHOLD_MS;

      resolved.location = {
        latitude: userContext.location.latitude,
        longitude: userContext.location.longitude,
        stale,
      };
    }

    // Resolve weather (requires location)
    if (dependencies.includes("weather") && userContext?.location) {
      const locationAge =
        Date.now() - userContext.location.updatedAt.toDate().getTime();
      const stale = locationAge > STALENESS_THRESHOLD_MS;

      if (!stale) {
        try {
          resolved.weather = await weatherService.getCurrentWeather(
            userContext.location.latitude,
            userContext.location.longitude
          );
        } catch (error) {
          console.error("Failed to fetch weather:", error);
          // Continue without weather - non-fatal
        }
      } else {
        console.log(
          `Skipping weather fetch for user ${userId}: location is stale ` +
            `(${Math.round(locationAge / 1000 / 60)} minutes old)`
        );
      }
    }

    // Resolve time
    if (dependencies.includes("time")) {
      const now = new Date();
      resolved.time = {
        localTime: now.toLocaleString("en-US", {
          timeZone: timezone,
          weekday: "long",
          year: "numeric",
          month: "long",
          day: "numeric",
          hour: "numeric",
          minute: "2-digit",
        }),
        timezone,
        dayOfWeek: now.toLocaleDateString("en-US", {
          timeZone: timezone,
          weekday: "long",
        }),
      };
    }

    return resolved;
  }
}

export const contextResolver = new ContextResolver();
