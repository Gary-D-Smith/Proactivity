/**
 * Anthropic API service for Cloud Functions
 */

import { defineSecret } from "firebase-functions/params";
import {
  AnthropicResponse,
  ResolvedContext,
  SuggestionEntry,
} from "../models/types";
import { buildResult, sectionsSchema, SHORT_PROPERTIES } from "./resultSections";

// Stored in Secret Manager; functions that call Claude must list it in `secrets`
export const anthropicApiKey = defineSecret("ANTHROPIC_API_KEY");

const ANTHROPIC_API_URL = "https://api.anthropic.com/v1/messages";
const DEFAULT_MODEL = "claude-haiku-5-5";
// Thinking tokens count toward this limit, so leave room beyond the visible answer.
const DEFAULT_MAX_TOKENS = 8192;

// Base tool — card/text widgets
const OUTPUT_TOOL = {
  name: "format_response",
  strict: true,
  description: "Always use this tool to format your response.",
  input_schema: {
    type: "object",
    additionalProperties: false,
    properties: {
      emoji: {
        type: "string",
        description: "A single emoji that best represents the response",
      },
      sections: sectionsSchema(false),
      sources: {
        type: "array",
        description: "List of web sources used. Only include when web search was used.",
        items: {
          type: "object",
          additionalProperties: false,
          properties: {
            title: { type: "string", description: "Page title" },
            url: { type: "string", description: "Full URL" },
          },
          required: ["title", "url"],
        },
      },
    },
    required: ["emoji", "sections"],
  },
};

// Map tool — place name only; iOS resolves real coordinates via MKLocalSearch
const MAP_OUTPUT_TOOL = {
  name: "format_response",
  strict: true,
  description: "Always use this tool to format your response.",
  input_schema: {
    type: "object",
    additionalProperties: false,
    properties: {
      emoji: {
        type: "string",
        description: "A single emoji that best represents the response",
      },
      sections: sectionsSchema(true),
      tagline: {
        type: "string",
        description: "A short 5-10 word motivational phrase encouraging the user to visit. Plain text only — no markdown, no asterisks.",
      },
      placeName: {
        type: "string",
        description: "The full, searchable name of the specific place or landmark — e.g. 'Grounds For Sculpture, Hamilton, NJ'. Be specific enough that it can be found via a map search.",
      },
      shortName: {
        type: "string",
        description: "A short display name for the place — just the venue or landmark name, no address or city. E.g. 'Grounds For Sculpture'.",
      },
      imageTitle: {
        type: "string",
        description: "The name of the place for the widget header — max 3 words.",
      },
      shortCaption: {
        type: "string",
        description: "A punchy reason to visit — max 5 short words, about 30 characters. Shown on the widget.",
      },
      sources: {
        type: "array",
        description: "List of web sources cited in your response. Only include when web search was used.",
        items: {
          type: "object",
          additionalProperties: false,
          properties: {
            title: { type: "string", description: "Page title" },
            url: { type: "string", description: "Full URL" },
          },
          required: ["title", "url"],
        },
      },
    },
    required: ["emoji", "sections", "tagline", "placeName", "shortName", "imageTitle", "shortCaption"],
  },
};

// Photo tool — imageQuery is searched via Google Custom Search server-side
const PHOTO_OUTPUT_TOOL = {
  name: "format_response",
  strict: true,
  description: "Always use this tool to format your response.",
  input_schema: {
    type: "object",
    additionalProperties: false,
    properties: {
      emoji: {
        type: "string",
        description: "A single emoji that best represents the response",
      },
      sections: sectionsSchema(false),
      imageQuery: {
        type: "string",
        description: "A short, specific search query (3-6 words) to find a relevant image — e.g. 'Grounds for Sculpture Hamilton NJ' or 'street art Melbourne laneway'. Be specific enough to return a meaningful photo.",
      },
      imageTitle: {
        type: "string",
        description: "The name of the place, app, or subject shown in the image — max 3 words. Shown as the widget title overlaid on the photo.",
      },
      shortCaption: {
        type: "string",
        description: "A punchy, relevant caption — max 5 short words, about 30 characters. Shown under the image title on the widget.",
      },
      sources: {
        type: "array",
        description: "List of web sources cited in your response. Only include when web search was used.",
        items: {
          type: "object",
          additionalProperties: false,
          properties: {
            title: { type: "string", description: "Page title" },
            url: { type: "string", description: "Full URL" },
          },
          required: ["title", "url"],
        },
      },
    },
    required: ["emoji", "sections", "imageQuery", "imageTitle", "shortCaption"],
  },
};

// Anthropic web search tool (server-side — Anthropic runs the searches)
const WEB_SEARCH_TOOL = {
  type: "web_search_20250305",
  name: "web_search",
};

// Search near the user when their city is known, e.g. "Oklahoma City, OK"
function getWebSearchTool(placeName?: string) {
  const [city, region] = (placeName ?? "").split(",").map((part) => part.trim());
  if (!city) return WEB_SEARCH_TOOL;
  return {
    ...WEB_SEARCH_TOOL,
    user_location: { type: "approximate", city, ...(region && { region }) },
  };
}

const MAX_DISTANCE_MILES = 10;

/** The same tool with named fields in place of the list of sections */
function shortTool(tool: typeof OUTPUT_TOOL | typeof PHOTO_OUTPUT_TOOL) {
  const { sections: _sections, ...properties } = tool.input_schema.properties;
  return {
    ...tool,
    input_schema: {
      ...tool.input_schema,
      properties: { ...SHORT_PROPERTIES, ...properties },
      required: ["headline", "detail", ...tool.input_schema.required.filter((name) => name !== "sections")],
    },
  };
}

function getOutputTool(widgetType?: string, outputLength?: string) {
  if (widgetType === "map") return MAP_OUTPUT_TOOL;
  const tool = widgetType === "photo" ? PHOTO_OUTPUT_TOOL : OUTPUT_TOOL;
  return outputLength === "short" && widgetType !== "list" ? shortTool(tool) : tool;
}

function getLengthInstruction(outputLength?: string): string {
  switch (outputLength) {
    case "short":
      return "Be brief, specific and concrete. A headline is at most 9 words, the line under it at most 15, and a list item's text at most 12. " +
        "Let the time, weather and location shape the idea, but never write the clock time, temperature, wind speed or humidity. " +
        "Stay true to what the task asks for: a creative prompt asks the user to make something, not just to go outside.";
    case "medium": return "Keep the text of all sections combined to 2-3 sentences maximum. No preamble, no filler.";
    case "long":   return "Keep the text of all sections combined to one short paragraph (4-5 sentences) maximum.";
    default:       return "Keep the text of all sections combined to 2-3 sentences maximum. No preamble, no filler.";
  }
}

/** The temperature (°F) and wind (mph) in words, such as "cold, breezy" */
function describeFeel(temperature: number, windSpeed: number): string {
  const steps: Array<[number, string]> = [[32, "freezing"], [50, "cold"], [65, "cool"], [80, "warm"], [90, "hot"]];
  const feel = steps.find(([limit]) => temperature < limit)?.[1] ?? "very hot";
  const wind = windSpeed >= 18 ? "windy" : windSpeed >= 8 ? "breezy" : "calm";
  return `${feel}, ${wind}`;
}

export class AnthropicService {
  /**
   * Create a chat completion using Anthropic's API.
   * Uses tool use to guarantee structured JSON output.
   * When needsWebSearch is true, includes the web_search tool and runs
   * a tool-use loop so Claude can search before calling format_response.
   */
  async createChatCompletion(
    prompt: string,
    options?: {
      model?: string;
      maxTokens?: number;
      systemPrompt?: string;
      widgetType?: string;
      needsWebSearch?: boolean;
      outputLength?: string;
      placeName?: string;
    }
  ): Promise<string> {
    const apiKey = anthropicApiKey.value();
    if (!apiKey) {
      throw new Error("ANTHROPIC_API_KEY is not configured");
    }

    const outputTool = getOutputTool(options?.widgetType, options?.outputLength);
    const tools = options?.needsWebSearch
      ? [getWebSearchTool(options.placeName), outputTool]
      : [outputTool];

    const headers: Record<string, string> = {
      "Content-Type": "application/json",
      "x-api-key": apiKey,
      "anthropic-version": "2023-06-01",
    };
    if (options?.needsWebSearch) {
      headers["anthropic-beta"] = "web-search-2025-03-05";
    }

    const messages: Array<{ role: string; content: unknown }> = [
      { role: "user", content: prompt },
    ];

    // Keep going until Claude calls format_response. Web searches run on
    // Anthropic's side within a request.
    let lastText: string | undefined;
    const MAX_ITERATIONS = 5;
    for (let i = 0; i < MAX_ITERATIONS; i++) {
      const requestBody: Record<string, unknown> = {
        model: options?.model ?? DEFAULT_MODEL,
        max_tokens: options?.maxTokens ?? DEFAULT_MAX_TOKENS,
        messages,
        tools,
        // When web search is enabled, let Claude decide which tool to call.
        // Otherwise force format_response directly.
        tool_choice: options?.needsWebSearch
          ? { type: "auto" }
          : { type: "tool", name: "format_response" },
        output_config: { effort: "low" },
      };
      const lengthInstruction = getLengthInstruction(options?.outputLength);
      const webSearchInstruction = options?.needsWebSearch
        ? "After searching, populate the sources array in format_response with the title and URL of each source you used. Use the actual article title as the source title — not the domain name."
        : "";
      const systemPrompt = [
        options?.systemPrompt,
        webSearchInstruction,
        lengthInstruction,
        "Always give your final answer by calling the format_response tool, never as plain text.",
      ].filter(Boolean).join("\n\n");
      requestBody.system = systemPrompt;

      const response = await fetch(ANTHROPIC_API_URL, {
        method: "POST",
        headers,
        body: JSON.stringify(requestBody),
      });

      if (!response.ok) {
        const errorText = await response.text();
        throw new Error(`Anthropic API error: ${response.status} - ${errorText}`);
      }

      const data = (await response.json()) as AnthropicResponse;

      console.log(`[Anthropic] iteration=${i} stop_reason=${data.stop_reason} blocks=${JSON.stringify(data.content.map(b => ({ type: b.type, name: b.name })))}`);

      const usage = data.usage;
      console.log(
        `[Anthropic] usage model=${data.model} input=${usage?.input_tokens ?? 0} output=${usage?.output_tokens ?? 0} ` +
          `cache_write=${usage?.cache_creation_input_tokens ?? 0} cache_read=${usage?.cache_read_input_tokens ?? 0} ` +
          `web_searches=${usage?.server_tool_use?.web_search_requests ?? 0}`
      );

      // These responses can hold an incomplete tool call, so never use their content
      if (["refusal", "max_tokens", "schema_enforcement_failed"].includes(data.stop_reason)) {
        throw new Error(`Anthropic response unusable: stop_reason=${data.stop_reason}`);
      }

      // Check if Claude called format_response — we're done
      const formatCall = data.content.find(
        (block) => block.type === "tool_use" && block.name === "format_response"
      );
      if (formatCall?.input) {
        console.log(`[Anthropic] format_response input keys: ${Object.keys(formatCall.input).join(", ")}`);
        return JSON.stringify(buildResult(formatCall.input, options?.outputLength));
      }

      // Send the turn back unchanged, thinking blocks included
      messages.push({ role: "assistant", content: data.content });

      // Long web searches can pause mid-turn; resending lets Claude resume
      if (data.stop_reason === "pause_turn") continue;

      // Claude answered without the tool: ask for it
      const text = data.content
        .filter((block) => block.type === "text")
        .map((block) => block.text ?? "")
        .join("");
      if (text) lastText = text;
      console.log(`[Anthropic] no format_response call, asking again (text=${!!text})`);
      messages.push({
        role: "user",
        content: "Now call the format_response tool with your final answer.",
      });
    }

    // Fallback: plain text is better than nothing
    if (lastText) return lastText;

    throw new Error("No format_response received after tool-use loop");
  }

  /**
   * Create a completion with resolved trigger context.
   */
  async createTriggeredCompletion(
    basePrompt: string,
    triggerContext: {
      triggerType: string;
      currentTime: Date;
      additionalContext?: Record<string, unknown>;
      resolvedContext?: ResolvedContext;
      widgetType?: string;
      needsWebSearch?: boolean;
      outputLength?: string;
      recentSuggestions?: SuggestionEntry[];
    }
  ): Promise<string> {
    const contextualPrompt = this.buildContextualPrompt(basePrompt, triggerContext);
    return this.createChatCompletion(contextualPrompt, {
      widgetType: triggerContext.widgetType,
      needsWebSearch: triggerContext.needsWebSearch,
      outputLength: triggerContext.outputLength,
      placeName: triggerContext.resolvedContext?.location?.placeName,
    });
  }

  private buildContextualPrompt(
    basePrompt: string,
    context: {
      triggerType: string;
      currentTime: Date;
      additionalContext?: Record<string, unknown>;
      resolvedContext?: ResolvedContext;
      outputLength?: string;
      recentSuggestions?: SuggestionEntry[];
    }
  ): string {
    let prompt = "";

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

    if (context.resolvedContext?.location) {
      const loc = context.resolvedContext.location;
      const coordinates = `${loc.latitude.toFixed(4)}, ${loc.longitude.toFixed(4)}`;
      prompt += loc.placeName
        ? `User location: ${loc.placeName} (${coordinates})`
        : `User location: ${coordinates}`;
      if (loc.stale) prompt += " (approximate - not recently updated)";
      prompt +=
        `\nOnly suggest places and events within about ${MAX_DISTANCE_MILES} miles of the user location, ` +
        "the closer the better, unless the task below asks for somewhere further away. " +
        "Check the address of anything you find before you suggest it.\n";
    }

    if (context.resolvedContext?.weather) {
      const w = context.resolvedContext.weather;
      // Short results kept quoting the numbers, so they only get the weather in words
      prompt += context.outputLength === "short"
        ? `Current weather: ${w.description}, ${describeFeel(w.temperature, w.windSpeed)}`
        : `Current weather: ${w.description}, ${Math.round(w.temperature)}°F, humidity ${w.humidity}%, wind ${Math.round(w.windSpeed)} mph`;
      if (!w.isDay) prompt += " (nighttime)";
      prompt += "\n";
    }

    if (context.additionalContext) {
      for (const [key, value] of Object.entries(context.additionalContext)) {
        prompt += `${key}: ${JSON.stringify(value)}\n`;
      }
    }

    if (context.recentSuggestions && context.recentSuggestions.length > 0) {
      const list = context.recentSuggestions.map((s) => `- ${s.value}`).join("\n");
      prompt += `\nPreviously suggested — do not repeat these. Some are from other places the user has been, so they do not show where the user is now:\n${list}\n`;
    }

    prompt += "\n" + basePrompt;
    return prompt;
  }
}

// Singleton instance
export const anthropicService = new AnthropicService();
