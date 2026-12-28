/**
 * Cloud Tasks scheduler service
 * Handles scheduling and cancelling experience trigger tasks
 */

import { CloudTasksClient } from "@google-cloud/tasks";
import * as admin from "firebase-admin";
import { FieldValue } from "firebase-admin/firestore";
import { GoogleAuth } from "google-auth-library";

const tasksClient = new CloudTasksClient();

// Lazy getter to avoid accessing firestore before initializeApp()
const getDb = () => admin.firestore();

// These will be set from environment/config
const PROJECT_ID = "proactivity-9c675";
const LOCATION = "us-central1";
const QUEUE_NAME = "experience-triggers";

// The URL of our HTTP endpoint that executes triggers
export const getServiceUrl = () => {
  // In production, this would be the Cloud Run URL
  return `https://us-central1-${PROJECT_ID}.cloudfunctions.net/executeExperienceTrigger`;
};

const googleAuth = new GoogleAuth();
let serviceAccountEmail: string | undefined;

/** The service account the functions run as; tasks are signed with it. */
export async function getServiceAccountEmail(): Promise<string> {
  if (!serviceAccountEmail) {
    const { client_email: email } = await googleAuth.getCredentials();
    if (!email) throw new Error("Could not determine the service account email");
    serviceAccountEmail = email;
  }
  return serviceAccountEmail;
}

interface ScheduleTaskParams {
  userId: string;
  experienceId: string;
  intervalMinutes: number;
}

/**
 * Schedule a task to execute an experience trigger
 */
export async function scheduleExperienceTask(
  params: ScheduleTaskParams
): Promise<string> {
  const { userId, experienceId, intervalMinutes } = params;

  const queuePath = tasksClient.queuePath(PROJECT_ID, LOCATION, QUEUE_NAME);

  // Calculate when the task should run
  const scheduleTime = new Date();
  scheduleTime.setMinutes(scheduleTime.getMinutes() + intervalMinutes);

  // Create a unique task name
  const taskName = `${queuePath}/tasks/${userId}-${experienceId}-${Date.now()}`;

  const payload = JSON.stringify({
    userId,
    experienceId,
  });

  const task = {
    name: taskName,
    httpRequest: {
      url: getServiceUrl(),
      httpMethod: "POST" as const,
      headers: {
        "Content-Type": "application/json",
      },
      body: Buffer.from(payload).toString("base64"),
      // Lets the endpoint verify that the request really came from this queue
      oidcToken: {
        serviceAccountEmail: await getServiceAccountEmail(),
        audience: getServiceUrl(),
      },
    },
    scheduleTime: {
      seconds: Math.floor(scheduleTime.getTime() / 1000),
    },
  };

  try {
    const [response] = await tasksClient.createTask({
      parent: queuePath,
      task,
    });

    const createdTaskName = response.name || taskName;

    // Store the task reference in Firestore for later cancellation
    await getDb()
      .collection("users")
      .doc(userId)
      .collection("scheduledTasks")
      .doc(experienceId)
      .set({
        taskName: createdTaskName,
        experienceId,
        scheduledFor: scheduleTime,
        intervalMinutes,
        createdAt: FieldValue.serverTimestamp(),
      });

    console.log(`Scheduled task ${createdTaskName} for ${scheduleTime}`);
    return createdTaskName;
  } catch (error) {
    console.error("Error scheduling task:", error);
    throw error;
  }
}

/**
 * Cancel a scheduled task for an experience
 */
export async function cancelExperienceTask(
  userId: string,
  experienceId: string
): Promise<void> {
  try {
    // Get the task reference from Firestore
    const taskDoc = await getDb()
      .collection("users")
      .doc(userId)
      .collection("scheduledTasks")
      .doc(experienceId)
      .get();

    if (!taskDoc.exists) {
      console.log(`No scheduled task found for ${userId}/${experienceId}`);
      return;
    }

    const taskData = taskDoc.data();
    const taskName = taskData?.taskName;

    if (taskName) {
      try {
        await tasksClient.deleteTask({ name: taskName });
        console.log(`Cancelled task ${taskName}`);
      } catch (deleteError: unknown) {
        // Task might already have been executed or expired
        const errorCode = (deleteError as { code?: number }).code;
        if (errorCode === 5) {
          // NOT_FOUND
          console.log(`Task ${taskName} not found (already executed or expired)`);
        } else {
          throw deleteError;
        }
      }
    }

    // Remove the task reference from Firestore
    await taskDoc.ref.delete();
  } catch (error) {
    console.error("Error cancelling task:", error);
    throw error;
  }
}

/**
 * Reschedule a task (cancel existing and create new)
 */
export async function rescheduleExperienceTask(
  params: ScheduleTaskParams
): Promise<string> {
  // Cancel any existing task first
  await cancelExperienceTask(params.userId, params.experienceId);

  // Schedule a new one
  return scheduleExperienceTask(params);
}
