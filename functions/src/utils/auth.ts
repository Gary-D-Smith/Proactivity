/**
 * Caller checks shared by every endpoint.
 */

import { CallableRequest, HttpsError, Request } from "firebase-functions/v2/https";
import { OAuth2Client } from "google-auth-library";

/**
 * Returns the signed-in caller's uid. The app also sends its userId; if that
 * doesn't match the signed-in account, the call is rejected.
 */
export function requireUid(request: CallableRequest<unknown>): string {
  const uid = request.auth?.uid;
  if (!uid) {
    throw new HttpsError("unauthenticated", "You must be signed in");
  }
  const claimed = (request.data as { userId?: unknown } | null)?.userId;
  if (claimed && claimed !== uid) {
    throw new HttpsError("permission-denied", "userId does not match the signed-in user");
  }
  return uid;
}

const oauthClient = new OAuth2Client();

/**
 * True only if the request carries a Google-signed token issued for this URL to
 * our own service account, which is how Cloud Tasks identifies itself.
 */
export async function isFromCloudTasks(
  req: Request,
  audience: string,
  serviceAccountEmail: string
): Promise<boolean> {
  const match = /^Bearer (.+)$/.exec(req.header("authorization") ?? "");
  if (!match) return false;
  try {
    const ticket = await oauthClient.verifyIdToken({ idToken: match[1], audience });
    const payload = ticket.getPayload();
    return payload?.email_verified === true && payload.email === serviceAccountEmail;
  } catch (error) {
    console.warn("Rejected task token:", error instanceof Error ? error.message : error);
    return false;
  }
}
