/**
 * Firestore data models for Proactivity app
 */

// Trigger configuration types
export type TriggerType = "interval" | "time" | "weather" | "location_change";

export interface IntervalTriggerConfig {
  type: "interval";
  intervalMinutes: number; // e.g., 1, 5, 15, 60
}

export interface TimeTriggerConfig {
  type: "time";
  cronExpression: string; // e.g., "0 7 * * *" for 7am daily
  timezone: string; // e.g., "America/Los_Angeles"
}

export interface WeatherTriggerConfig {
  type: "weather";
  condition: "rain" | "snow" | "clear" | "cloudy" | "any_change";
  location?: {
    lat: number;
    lng: number;
  };
}

export interface LocationChangeTriggerConfig {
  type: "location_change";
  distanceThresholdMiles?: number; // default 1.0
}

export type TriggerConfig =
  | IntervalTriggerConfig
  | TimeTriggerConfig
  | WeatherTriggerConfig
  | LocationChangeTriggerConfig;

// Context dependency types
export type ContextDependency = "location" | "weather" | "time";

// User context document stored at users/{userId}/context/latest
export interface UserContextDoc {
  location?: {
    latitude: number;
    longitude: number;
    placeName?: string; // e.g. "Oklahoma City, OK"
    updatedAt: FirebaseFirestore.Timestamp;
  };
  lastKnownLocation?: {
    latitude: number;
    longitude: number;
    updatedAt: FirebaseFirestore.Timestamp;
  };
  lastLocationChangeTriggerAt?: FirebaseFirestore.Timestamp;
  updatedAt: FirebaseFirestore.Timestamp;
}

// Weather data fetched from Open-Meteo
export interface WeatherContext {
  temperature: number; // °F
  description: string;
  weatherCode: number;
  humidity: number;
  windSpeed: number; // mph
  isDay: boolean;
}

// Resolved context passed to prompt builder
export interface ResolvedContext {
  location?: {
    latitude: number;
    longitude: number;
    placeName?: string;
    stale: boolean;
  };
  weather?: WeatherContext;
  time?: {
    localTime: string;
    timezone: string;
    dayOfWeek: string;
  };
  locationChanged?: boolean;
  previousLocation?: {
    latitude: number;
    longitude: number;
  };
}

// Experience definition stored in Firestore
export interface FirestoreExperience {
  experienceId: string;
  title: string;
  description: string;
  emoji: string;
  prompt: string;
  triggerConfig: TriggerConfig;
  contextDependencies?: ContextDependency[];
  outputSpec: {
    style: string;
    widget?: string;       // "card" | "map" | "photo" | "list" | "carousel"
    includeImages?: boolean;
  };
  needsWebSearch?: boolean;
  outputLength?: string;  // "short" | "medium" | "long"
  createdAt: FirebaseFirestore.Timestamp;
  updatedAt: FirebaseFirestore.Timestamp;
}

// User document in Firestore
export interface FirestoreUser {
  userId: string;
  fcmToken: string | null;
  enabledExperienceIds: string[];
  isPaused?: boolean;
  timezone: string;
  createdAt: FirebaseFirestore.Timestamp;
  updatedAt: FirebaseFirestore.Timestamp;
}

// Processing state for experience execution
export type ProcessingState = "idle" | "processing" | "completed" | "failed";

// A single historical suggestion entry (used to prevent repetition)
export interface SuggestionEntry {
  value: string;                           // placeName | imageQuery | truncated message
  generatedAt: FirebaseFirestore.Timestamp;
}

// Result stored per user per experience
export interface FirestoreUserResult {
  experienceId: string;
  experienceTitle: string;
  experienceEmoji: string;
  result: string;           // Raw AI response JSON: {"emoji":"...","message":"..."}
  outputEmoji?: string;     // Extracted from result for easy access
  imageUrl?: string;
  generatedAt: FirebaseFirestore.Timestamp;
  triggerType: TriggerType;
  // Processing state visibility
  processingState: ProcessingState;
  processingStartedAt?: FirebaseFirestore.Timestamp;
  error?: string;
  // Anti-repetition: last N suggestions for this experience
  recentSuggestions?: SuggestionEntry[];
}

// Data sent to iOS app via Firestore sync
export interface SyncableResult {
  experienceId: string;
  experienceTitle: string;
  experienceEmoji: string;
  result: string;
  imageUrl?: string;
  generatedAt: string; // ISO8601 string for JSON serialization
}

// FCM silent push payload
export interface SilentPushPayload {
  type: "new_result";
  experienceId: string;
  timestamp: string;
}

// Anthropic API types
export interface AnthropicMessage {
  role: "user" | "assistant";
  content: string;
}

export interface AnthropicRequest {
  model: string;
  max_tokens: number;
  messages: AnthropicMessage[];
}

export interface AnthropicResponse {
  id: string;
  type: string;
  role: string;
  content: Array<{
    type: string;
    text?: string;
    input?: Record<string, unknown>;
    name?: string;
    id?: string;
    output?: string;
  }>;
  model: string;
  stop_reason: string;
  usage: {
    input_tokens: number;
    output_tokens: number;
    cache_creation_input_tokens?: number | null;
    cache_read_input_tokens?: number | null;
    server_tool_use?: { web_search_requests?: number } | null;
  };
}

// Trigger evaluation context
export interface TriggerContext {
  currentTime: Date;
  lastRunTime?: Date;
  weatherData?: {
    condition: string;
    temperature: number;
    humidity: number;
  };
  locationChanged?: boolean;
  previousWeatherCondition?: string;
}
