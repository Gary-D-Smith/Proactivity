/**
 * Anthropic API service for Cloud Functions
 */

import { defineString } from "firebase-functions/params";
import {
  AnthropicRequest,
  AnthropicResponse,
  ResolvedContext,
} from "../models/types";

// Define the API key as a Firebase secret/param
const anthropicApiKey = defineString("ANTHROPIC_API_KEY");

const ANTHROPIC_API_URL = "https://api.anthropic.com/v1/messages";
const DEFAULT_MODEL = "claude-sonnet-4-5-20250929";
const DEFAULT_MAX_TOKENS = 1024;

export class AnthropicService {
  /**
   * Create a chat completion using Anthropic's API
   */
  async createChatCompletion(
    prompt: string,
    options?: {
      model?: string;
      maxTokens?: number;
      systemPrompt?: string;
    }
  ): Promise<string> {
    const apiKey = anthropicApiKey.value();

    if (!apiKey) {
      throw new Error("ANTHROPIC_API_KEY is not configured");
    }

    const requestBody: AnthropicRequest & { system?: string } = {
      model: options?.model ?? DEFAULT_MODEL,
      max_tokens: options?.maxTokens ?? DEFAULT_MAX_TOKENS,
      messages: [
        {
          role: "user",
          content: prompt,
        },
      ],
    };

    if (options?.systemPrompt) {
      requestBody.system = options.systemPrompt;
    }

    const response = await fetch(ANTHROPIC_API_URL, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "x-api-key": apiKey,
        "anthropic-version": "2023-06-01",
      },
      body: JSON.stringify(requestBody),
    });

    if (!response.ok) {
      const errorText = await response.text();
      throw new Error(
        `Anthropic API error: ${response.status} - ${errorText}`
      );
    }

    const data = (await response.json()) as AnthropicResponse;

    // Extract text from content blocks
    const textContent = data.content.find((block) => block.type === "text");
    if (!textContent) {
      throw new Error("No text content in Anthropic response");
    }

    return textContent.text;
  }

  /**
   * Create a completion with context about the trigger
   */
  async createTriggeredCompletion(
    basePrompt: string,
    triggerContext: {
      triggerType: string;
      currentTime: Date;
      additionalContext?: Record<string, unknown>;
      resolvedContext?: ResolvedContext;
    }
  ): Promise<string> {
    // Build a context-aware prompt
    const contextualPrompt = this.buildContextualPrompt(
      basePrompt,
      triggerContext
    );

    return this.createChatCompletion(contextualPrompt);
  }

  private buildContextualPrompt(
    basePrompt: string,
    context: {
      triggerType: string;
      currentTime: Date;
      additionalContext?: Record<string, unknown>;
      resolvedContext?: ResolvedContext;
    }
  ): string {
    let prompt = "";

    // Time context (use resolved time if available, otherwise fallback)
    if (context.resolvedContext?.time) {
      prompt += `Current time: ${context.resolvedContext.time.localTime}\n`;
      prompt += `Day of week: ${context.resolvedContext.time.dayOfWeek}\n`;
    } else {
      const timeStr = context.currentTime.toLocaleString("en-US", {
        weekday: "long",
        year: "numeric",
        month: "long",
        day: "numeric",
        hour: "numeric",
        minute: "2-digit",
        timeZoneName: "short",
      });
      prompt += `Current time: ${timeStr}\n`;
    }

    // Location context
    if (context.resolvedContext?.location) {
      const loc = context.resolvedContext.location;
      prompt += `User location: ${loc.latitude.toFixed(4)}, ${loc.longitude.toFixed(4)}`;
      if (loc.stale) {
        prompt += " (approximate - not recently updated)";
      }
      prompt += "\n";
    }

    // Weather context
    if (context.resolvedContext?.weather) {
      const w = context.resolvedContext.weather;
      prompt += `Current weather: ${w.description}, `;
      prompt += `${w.temperature}°C, `;
      prompt += `humidity ${w.humidity}%, `;
      prompt += `wind ${w.windSpeed} km/h`;
      if (!w.isDay) prompt += " (nighttime)";
      prompt += "\n";
    }

    // Legacy additionalContext (timezone, etc.)
    if (context.additionalContext) {
      for (const [key, value] of Object.entries(context.additionalContext)) {
        prompt += `${key}: ${JSON.stringify(value)}\n`;
      }
    }

    prompt += "\n" + basePrompt;

    return prompt;
  }
}

// Singleton instance
export const anthropicService = new AnthropicService();
