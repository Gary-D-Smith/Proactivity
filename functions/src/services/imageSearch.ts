/**
 * Image search service — Google Places Photos + Unsplash fallback
 * Images are uploaded to Firebase Storage so URLs don't expire.
 */

import { defineSecret } from "firebase-functions/params";
import * as admin from "firebase-admin";
import { haversineDistanceMiles } from "../utils/geo";

export const unsplashKey = defineSecret("UNSPLASH_ACCESS_KEY");
export const placesApiKey = defineSecret("GOOGLE_PLACES_API_KEY");

/**
 * Search for an image. Tries Google Places Photos first, falls back to Unsplash.
 * For photo widgets only: Places returns null for non-place queries and Unsplash
 * takes over. For a specific place use findPlace, which never uses stock photos.
 */
export async function searchImage(query: string, userId: string): Promise<string | null> {
  const placeUrl = (await searchPlace(query))?.photoUrl;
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

export interface Coordinates {
  latitude: number;
  longitude: number;
}

/**
 * Look up a specific place: its Google Maps photo (saved to Storage), address,
 * and distance from the user. The photo is left out when Google has none, and
 * the app shows the map instead.
 */
export async function findPlace(
  placeName: string,
  userId: string,
  near?: Coordinates
): Promise<{ placePhotoUrl?: string; placeAddress?: string; distanceMiles?: number }> {
  const place = await searchPlace(placeName, near);
  if (!place) return {};
  const placePhotoUrl = place.photoUrl
    ? await uploadToStorage(place.photoUrl, placeName, userId)
    : null;
  return {
    ...(placePhotoUrl && { placePhotoUrl }),
    ...(place.address && { placeAddress: place.address }),
    ...(near && place.location && {
      distanceMiles: Math.round(10 * haversineDistanceMiles(
        near.latitude, near.longitude, place.location.latitude, place.location.longitude
      )) / 10,
    }),
  };
}

interface FoundPlace {
  photoUrl: string | null;
  address?: string;
  location?: Coordinates;
}

/**
 * Find the best match in the Google Places API (New), preferring places near
 * `near` so a name shared by several branches finds the closest one.
 */
async function searchPlace(query: string, near?: Coordinates): Promise<FoundPlace | null> {
  const key = placesApiKey.value();
  if (!key) {
    console.warn("[ImageSearch] GOOGLE_PLACES_API_KEY not configured");
    return null;
  }

  let searchRes: Response;
  try {
    searchRes = await fetch("https://places.googleapis.com/v1/places:searchText", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "X-Goog-Api-Key": key,
        "X-Goog-FieldMask": "places.photos,places.shortFormattedAddress,places.location",
      },
      body: JSON.stringify({
        textQuery: query,
        maxResultCount: 1,
        ...(near && {
          locationBias: {
            circle: {
              center: { latitude: near.latitude, longitude: near.longitude },
              radius: 20000,
            },
          },
        }),
      }),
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
    places?: Array<{
      photos?: Array<{ name: string }>;
      shortFormattedAddress?: string;
      location?: Coordinates;
    }>;
  };
  const place = searchData.places?.[0];
  if (!place) return null;
  const photoName = place.photos?.[0]?.name;
  return {
    photoUrl: photoName ? await fetchPhotoUrl(photoName, key) : null,
    address: place.shortFormattedAddress,
    location: place.location,
  };
}

/** Get a direct (temporary) URL for a Places photo. */
async function fetchPhotoUrl(photoName: string, key: string): Promise<string | null> {
  // skipHttpRedirect=true returns the URL instead of redirecting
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
