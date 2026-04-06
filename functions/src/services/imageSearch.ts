/**
 * Image search service — Google Places Photos + Unsplash fallback
 * Images are uploaded to Firebase Storage so URLs don't expire.
 */

import { defineSecret } from "firebase-functions/params";
import * as admin from "firebase-admin";

export const unsplashKey = defineSecret("UNSPLASH_ACCESS_KEY");
export const placesApiKey = defineSecret("GOOGLE_PLACES_API_KEY");

/**
 * Search for an image. Tries Google Places Photos first, falls back to Unsplash.
 * For map widgets pass the place name directly — Places is the right source.
 * For general photo widgets, Places will return null for non-place queries and
 * Unsplash takes over.
 */
export async function searchImage(query: string, userId: string): Promise<string | null> {
  const placeUrl = await searchPlacePhoto(query);
  if (placeUrl) {
    console.log(`[ImageSearch] Places photo found for: ${query} → ${placeUrl.slice(0, 80)}...`);
    return uploadToStorage(placeUrl, query, userId);
  }
  console.log(`[ImageSearch] No Places result, trying Unsplash for: ${query}`);
  const unsplashUrl = await searchUnsplash(query);
  if (unsplashUrl) return uploadToStorage(unsplashUrl, query, userId);
  return null;
}

/**
 * Download an image from a (potentially expiring) URL and upload to Firebase Storage.
 * Returns a permanent public download URL.
 */
/**
 * Download an image and upload to Firebase Storage (private).
 * Returns the Storage path (e.g. "experience-images/abc.jpg") — not a URL.
 * iOS downloads it via FirebaseStorage SDK using the app's auth.
 */
async function uploadToStorage(sourceUrl: string, label: string, userId: string): Promise<string | null> {
  try {
    const res = await fetch(sourceUrl);
    if (!res.ok) {
      console.warn(`[ImageSearch] Failed to download image (${res.status}): ${sourceUrl.slice(0, 80)}`);
      return null;
    }
    const buffer = Buffer.from(await res.arrayBuffer());
    const contentType = res.headers.get("content-type") ?? "image/jpeg";
    const ext = contentType.includes("png") ? "png" : contentType.includes("webp") ? "webp" : "jpg";
    const storagePath = `experience-images/${userId}/${Date.now()}-${label.replace(/\s+/g, "-").slice(0, 40)}.${ext}`;

    const bucket = admin.storage().bucket("proactivity-9c675.firebasestorage.app");
    const file = bucket.file(storagePath);
    await file.save(buffer, { metadata: { contentType } });
    console.log(`[ImageSearch] Uploaded to Storage: ${storagePath}`);
    return storagePath;
  } catch (err) {
    console.error("[ImageSearch] Storage upload error:", err);
    return null;
  }
}

/**
 * Fetch a venue photo from Google Places API (New).
 * Returns a direct photoUri or null if no results.
 */
export async function searchPlacePhoto(query: string): Promise<string | null> {
  const key = placesApiKey.value();
  if (!key) {
    console.warn("[ImageSearch] GOOGLE_PLACES_API_KEY not configured");
    return null;
  }

  // Step 1: Text Search to find the place and its photo references
  let searchRes: Response;
  try {
    searchRes = await fetch("https://places.googleapis.com/v1/places:searchText", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "X-Goog-Api-Key": key,
        "X-Goog-FieldMask": "places.photos",
      },
      body: JSON.stringify({ textQuery: query, maxResultCount: 1 }),
    });
  } catch (err) {
    console.error("[ImageSearch] Places searchText fetch error:", err);
    return null;
  }

  if (!searchRes.ok) {
    const body = await searchRes.text();
    console.warn(`[ImageSearch] Places searchText ${searchRes.status}: ${body}`);
    return null;
  }

  const searchData = await searchRes.json() as {
    places?: Array<{ photos?: Array<{ name: string }> }>;
  };
  const photoName = searchData.places?.[0]?.photos?.[0]?.name;
  if (!photoName) return null;

  // Step 2: Fetch the photo URI (skipHttpRedirect=true returns the URL instead of redirecting)
  let photoRes: Response;
  try {
    photoRes = await fetch(
      `https://places.googleapis.com/v1/${photoName}/media?maxHeightPx=1200&maxWidthPx=1200&skipHttpRedirect=true`,
      { headers: { "X-Goog-Api-Key": key } }
    );
  } catch (err) {
    console.error("[ImageSearch] Places photo fetch error:", err);
    return null;
  }

  if (!photoRes.ok) {
    console.warn(`[ImageSearch] Places photo media ${photoRes.status}`);
    return null;
  }

  const photoData = await photoRes.json() as { photoUri?: string };
  return photoData.photoUri ?? null;
}

/**
 * Fetch a random landscape photo from Unsplash matching the query.
 */
async function searchUnsplash(query: string): Promise<string | null> {
  const key = unsplashKey.value();
  if (!key) {
    console.warn("[ImageSearch] UNSPLASH_ACCESS_KEY not configured");
    return null;
  }

  let res: Response;
  try {
    res = await fetch(
      `https://api.unsplash.com/photos/random?query=${encodeURIComponent(query)}&orientation=landscape&client_id=${key}`
    );
  } catch (err) {
    console.error("[ImageSearch] Unsplash fetch error:", err);
    return null;
  }

  if (!res.ok) {
    const body = await res.text();
    console.warn(`[ImageSearch] Unsplash ${res.status}: ${body}`);
    return null;
  }

  const data = await res.json() as { urls?: { regular?: string } };
  const url = data.urls?.regular ?? null;
  if (url) console.log(`[ImageSearch] Unsplash found: ${url.slice(0, 60)}...`);
  return url;
}
