/**
 * FCM Push Notification Service
 * Sends silent push notifications to iOS devices via FCM v1 API
 */

import * as admin from "firebase-admin";
import { SilentPushPayload } from "../models/types";

export class PushService {
  /**
   * Send a silent push notification to wake the iOS app
   */
  async sendSilentPush(
    fcmToken: string,
    experienceId: string
  ): Promise<boolean> {
    const payload: SilentPushPayload = {
      type: "new_result",
      experienceId,
      timestamp: new Date().toISOString(),
    };

    const message: admin.messaging.Message = {
      token: fcmToken,
      // iOS-specific configuration for silent push
      apns: {
        headers: {
          // Set priority to 5 for silent pushes (10 is for visible alerts)
          "apns-priority": "5",
          // Content available for background fetch
          "apns-push-type": "background",
        },
        payload: {
          aps: {
            // This makes it a silent push
            "content-available": 1,
          },
          // Custom data payload
          ...payload,
        },
      },
      // Also include data for cross-platform compatibility
      data: {
        type: payload.type,
        experienceId: payload.experienceId,
        timestamp: payload.timestamp,
      },
    };

    try {
      const response = await admin.messaging().send(message);
      console.log(`Silent push sent successfully: ${response}`);
      return true;
    } catch (error) {
      console.error("Error sending silent push:", error);

      // Handle specific FCM errors
      if (error instanceof Error) {
        const errorMessage = error.message;

        if (
          errorMessage.includes("registration-token-not-registered") ||
          errorMessage.includes("invalid-registration-token")
        ) {
          console.warn(`Invalid FCM token, should be removed: ${fcmToken}`);
          // Caller should handle token cleanup
          return false;
        }
      }

      throw error;
    }
  }

  /**
   * Send silent push to multiple devices
   */
  async sendSilentPushToMultiple(
    fcmTokens: string[],
    experienceId: string
  ): Promise<{ success: number; failure: number; invalidTokens: string[] }> {
    const results = {
      success: 0,
      failure: 0,
      invalidTokens: [] as string[],
    };

    // FCM has a limit of 500 tokens per multicast
    const batchSize = 500;
    const batches: string[][] = [];

    for (let i = 0; i < fcmTokens.length; i += batchSize) {
      batches.push(fcmTokens.slice(i, i + batchSize));
    }

    for (const batch of batches) {
      const payload: SilentPushPayload = {
        type: "new_result",
        experienceId,
        timestamp: new Date().toISOString(),
      };

      const message: admin.messaging.MulticastMessage = {
        tokens: batch,
        apns: {
          headers: {
            "apns-priority": "5",
            "apns-push-type": "background",
          },
          payload: {
            aps: {
              "content-available": 1,
            },
            ...payload,
          },
        },
        data: {
          type: payload.type,
          experienceId: payload.experienceId,
          timestamp: payload.timestamp,
        },
      };

      try {
        const response = await admin.messaging().sendEachForMulticast(message);

        results.success += response.successCount;
        results.failure += response.failureCount;

        // Collect invalid tokens for cleanup
        response.responses.forEach((resp, idx) => {
          if (!resp.success && resp.error) {
            const errorCode = resp.error.code;
            if (
              errorCode === "messaging/registration-token-not-registered" ||
              errorCode === "messaging/invalid-registration-token"
            ) {
              results.invalidTokens.push(batch[idx]);
            }
          }
        });
      } catch (error) {
        console.error("Error in batch send:", error);
        results.failure += batch.length;
      }
    }

    console.log(
      `Push results: ${results.success} success, ${results.failure} failures, ` +
        `${results.invalidTokens.length} invalid tokens`
    );

    return results;
  }

  /**
   * Validate an FCM token
   */
  async validateToken(fcmToken: string): Promise<boolean> {
    try {
      // Send a dry run message to validate the token
      await admin.messaging().send(
        {
          token: fcmToken,
          data: { test: "true" },
        },
        true // dry run
      );
      return true;
    } catch {
      return false;
    }
  }
}

// Singleton instance
export const pushService = new PushService();
