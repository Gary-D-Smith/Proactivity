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
import { haversineDistanceMiles } from "../utils/geo";

const getDb = () => admin.firestore();

const STALENESS_THRESHOLD_MS = 2 * 60 * 60 * 1000; // 2 hours
const LOCATION_CHANGE_COOLDOWN_MS = 4 * 60 * 60 * 1000; // 4 hours
const LOCATION_CHANGE_THRESHOLD_MILES = 1.0;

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

    // Detect location change (always computed when location is available)
    if (userContext?.location) {
      const current = userContext.location;
      const last = userContext.lastKnownLocation;

      if (last) {
        const distanceMiles = haversineDistanceMiles(
          last.latitude,
          last.longitude,
          current.latitude,
          current.longitude
        );

        if (distanceMiles >= LOCATION_CHANGE_THRESHOLD_MILES) {
          // Check cooldown — don't re-flag within 4 hours of last location-change trigger
          const lastTriggerAt = userContext.lastLocationChangeTriggerAt;
          const cooldownExpired =
            !lastTriggerAt ||
            Date.now() - lastTriggerAt.toDate().getTime() >= LOCATION_CHANGE_COOLDOWN_MS;

          if (cooldownExpired) {
            resolved.locationChanged = true;
            resolved.previousLocation = {
              latitude: last.latitude,
              longitude: last.longitude,
            };

            // Persist new lastKnownLocation + cooldown timestamp
            await getDb()
              .collection("users")
              .doc(userId)
              .collection("context")
              .doc("latest")
              .set(
                {
                  lastKnownLocation: {
                    latitude: current.latitude,
                    longitude: current.longitude,
                    updatedAt: current.updatedAt,
                  },
                  lastLocationChangeTriggerAt: admin.firestore.Timestamp.now(),
                },
                { merge: true }
              );
          }
        }
      } else {
        // First time we have a location — initialize lastKnownLocation
        await getDb()
          .collection("users")
          .doc(userId)
          .collection("context")
          .doc("latest")
          .set(
            {
              lastKnownLocation: {
                latitude: current.latitude,
                longitude: current.longitude,
                updatedAt: current.updatedAt,
              },
            },
            { merge: true }
          );
      }
    }

    return resolved;
  }
}

export const contextResolver = new ContextResolver();
