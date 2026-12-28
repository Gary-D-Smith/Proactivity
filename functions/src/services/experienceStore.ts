/**
 * Looks up shared experience definitions.
 *
 * Seeded documents use lowercase UUIDs, while iOS sends uppercase ones. The
 * seeded document is the source of truth, so it is always tried first.
 */

import * as admin from "firebase-admin";
import { FirestoreExperience } from "../models/types";

export async function getExperience(
  experienceId: string
): Promise<FirestoreExperience | null> {
  const experiences = admin.firestore().collection("experiences");
  const ids = [...new Set([experienceId.toLowerCase(), experienceId])];
  for (const id of ids) {
    const doc = await experiences.doc(id).get();
    if (doc.exists) return doc.data() as FirestoreExperience;
  }
  return null;
}
