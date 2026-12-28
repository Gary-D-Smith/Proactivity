/**
 * Results come back from Claude as a list of sections, so the app and widgets
 * can lay out each part. `message` is the same content as plain text, for share
 * sheets and for app versions that don't know about sections.
 */

export type SectionKind = "headline" | "text" | "copy" | "item" | "note";

export interface ResultSection {
  kind: SectionKind;
  text: string;
  title?: string;
  /** YYYY-MM-DD */
  date?: string;
  time?: string;
  place?: string;
}

const KINDS: SectionKind[] = ["headline", "text", "copy", "item", "note"];

/**
 * Longest each part of a short result can be, in words. The API doesn't enforce
 * lengths in a schema, so Claude is asked for less than this and anything over
 * is trimmed here.
 */
const SHORT_LIMITS = { headline: 14, detail: 24, item: 20 };

/** Build the `sections` tool property. Maps show the place name as the headline. */
export function sectionsSchema(isMap: boolean) {
  // Claude sees "copy" as "message", so it is only used for something to send
  const kinds = isMap ? ["text", "note"] : ["headline", "text", "message", "item", "note"];
  return {
    type: "array",
    description:
      "Your response, split into short sections that are easy to scan, in reading order. " +
      (isMap
        ? "The place's name, address and distance are already shown above your sections, so leave them out. " +
          "Use 1-3 'text' sections, each with a 1-3 word title saying what the detail is about, such as 'Good for working' or 'Quiet hours'. " +
          "Never use the place's name as a title or start a section with it. "
        : "For advice, nudges and prompts, use one 'headline' and then one 'text' that adds the specific how. " +
          "Only when the user should send words to another person, use a 'headline', a 'message' and one 'note' on why it helps. " +
          "For events or other lists, use one 'item' per entry with no headline and no introduction. " +
          "For a poem, joke, quote or anything meant to be read as one piece, use a single 'text' section and nothing else. ") +
      "Never repeat the same information in two sections.",
    items: {
      type: "object",
      additionalProperties: false,
      properties: {
        kind: {
          type: "string",
          enum: kinds,
          description:
            (isMap ? "" : "headline: the one thing to take away, at most 10 words. ") +
            "text: supporting detail. " +
            (isMap
              ? ""
              : "message: words to send to another person as is, with no quotation marks around them. Never use it for instructions or prompts to the user. " +
                "item: one entry in a list, such as an event. ") +
            "note: a minor aside.",
        },
        text: {
          type: "string",
          description:
            "The section's content. For an item, one short line on why it is worth it, without repeating its title, date, time or place. " +
            "Only 'text' and 'note' may use **bold** and *italic* markdown.",
        },
        title: {
          type: "string",
          description:
            "Required for an item: its name. For message: a 1-3 word label such as 'Try sending'. Optional 1-3 word label for text and note. Leave out for a headline.",
        },
        date: {
          type: "string",
          description: "Items only: the date as YYYY-MM-DD. Leave out if there is no single date.",
        },
        time: {
          type: "string",
          description: "Items only: the start time, such as '7:00 PM', or 'Anytime' if it is always open. Leave out if unknown.",
        },
        place: {
          type: "string",
          description: "Items only: the venue, or the town if there is no venue. Leave out if unknown.",
        },
      },
      required: ["kind", "text"],
    },
  };
}

/**
 * Tool properties for short results. Named fields instead of a list of sections,
 * so there is no room for stray labels or extra parts.
 */
export const SHORT_PROPERTIES = {
  headline: {
    type: "string",
    description: "Your answer to the task in one specific sentence of at most 9 words, such as the prompt, nudge or statement itself.",
  },
  detail: {
    type: "string",
    description:
      "One sentence of at most 15 words under the headline, adding the one detail that makes it easy to start or worth remembering. " +
      "If there is a message, say why sending it helps instead. No label or name for the activity, and don't repeat the headline.",
  },
  message: {
    type: "string",
    description:
      "Only when the task is to contact another person: the words to send them, ready to paste, with no quotation marks. Otherwise leave it out.",
  },
};

/** Drop a field name Claude wrote into the text itself, such as "Title: ". */
function stripFieldLabel(text: string): string {
  return text.replace(/^\W*(?:title|headline|subtitle|detail|text|note|message|label|caption)\W*:\W*(?=\S)/i, "");
}

function shortSections(input: Record<string, unknown>): ResultSection[] {
  const [headline, detail, message] = [input.headline, input.detail, input.message].map((value) =>
    stripFieldLabel(clean(value))
  );
  const sections: Array<Record<string, unknown>> = [{ kind: "headline", text: headline }];
  if (message) {
    sections.push({ kind: "copy", title: "Try sending", text: message });
    sections.push({ kind: "note", title: "Why it helps", text: detail });
  } else {
    sections.push({ kind: "text", text: detail });
  }
  return normalizeSections(sections.filter((section) => section.text));
}

/** Remove citation tags and markers that web search can leave in the text. */
function clean(value: unknown, keepMarkdown = false): string {
  if (typeof value !== "string") return "";
  let text = value.replace(/<\/?[a-z][^>]*>/gi, "").replace(/\[\[\d+\]\]/g, "");
  if (!keepMarkdown) {
    text = text
      .replace(/^#{1,6}\s+/gm, "")
      .replace(/\*\*([^*]+)\*\*/g, "$1")
      .replace(/\*([^*\n]+)\*/g, "$1");
  }
  return text.trim();
}

function isDate(value: string): boolean {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const date = new Date(`${value}T00:00:00Z`);
  return !isNaN(date.getTime()) && date.toISOString().startsWith(value);
}

export function normalizeSections(raw: unknown): ResultSection[] {
  if (!Array.isArray(raw)) return [];
  const sections: ResultSection[] = [];
  for (const entry of raw as Array<Record<string, unknown> | null>) {
    // Enum values can come back with different capitalization
    const rawKind = String(entry?.kind ?? "").toLowerCase();
    const kind = rawKind === "message" ? "copy" : KINDS.find((known) => known === rawKind) ?? "text";
    let text = clean(entry?.text, kind === "text" || kind === "note");
    let title = clean(entry?.title);
    // A section that only names the result, such as "Title: Cold-air reset", isn't content
    if (kind !== "item" && /^\W*title\W*:/i.test(text) && raw.length > 1) continue;
    text = stripFieldLabel(text);
    if (kind === "copy") text = text.replace(/^["“]([\s\S]*)["”]$/, "$1").trim();
    if (kind === "item" && !title) {
      title = text;
      text = "";
    }
    if (!text && !title) continue;
    if (!text && kind !== "item") {
      text = title;
      title = "";
    }

    const section: ResultSection = { kind, text };
    if (title && kind !== "headline") section.title = title;
    if (kind === "item") {
      const date = clean(entry?.date);
      const time = clean(entry?.time);
      const place = clean(entry?.place);
      if (isDate(date)) section.date = date;
      if (time) section.time = time;
      if (place) section.place = place;
    }
    sections.push(section);
  }
  return sections;
}

/** Trim to a word limit: whole sentences if possible, then a whole clause. */
function limitWords(text: string, max: number): string {
  const count = (value: string) => value.split(/\s+/).filter(Boolean).length;
  if (count(text) <= max) return text;

  const plain = clean(text);
  let kept = "";
  for (const sentence of plain.split(/(?<=[.!?])\s+/)) {
    const next = kept ? `${kept} ${sentence}` : sentence;
    if (count(next) > max) break;
    kept = next;
  }
  if (kept) return kept;

  const cut = plain.split(/\s+/).slice(0, max).join(" ");
  const clause = cut.match(/^([\s\S]*)[,;:—–]/)?.[1].trim() ?? "";
  return count(clause) >= max / 2 ? `${clause}.` : `${cut}…`;
}

/** Hold a short result to a headline and one line, plus the message if there is one to send. */
function shorten(sections: ResultSection[]): ResultSection[] {
  const isDetail = (section: ResultSection) => section.kind === "text" || section.kind === "note";
  const headline = sections.find((section) => section.kind === "headline");
  const items = sections.filter((section) => section.kind === "item");
  if (items.length > 0) {
    return items.map((item) => ({ ...item, text: limitWords(item.text, SHORT_LIMITS.item) }));
  }
  if (!headline) return sections;

  const message = sections.find((section) => section.kind === "copy");
  const details = sections.filter(isDetail);
  // Next to a message, the note on why it helps is worth more than extra setup
  const detail = message ? details.find((section) => section.kind === "note") ?? details[0] : details[0];
  const result: ResultSection[] = [{ ...headline, text: limitWords(headline.text, SHORT_LIMITS.headline) }];
  if (message) result.push(message);
  if (detail) {
    const line: ResultSection = { ...detail, text: limitWords(detail.text, SHORT_LIMITS.detail) };
    if (!message) {
      line.kind = "text";
      delete line.title;
    }
    result.push(line);
  }
  return result;
}

/** The place's name is already the headline, so take it out of the sections below it. */
function removePlaceName(sections: ResultSection[], names: string[]): ResultSection[] {
  const simplify = (value: string) => value.toLowerCase().replace(/^the\s+/, "").replace(/[^\p{L}\p{N}]+/gu, "");
  const known = names.map(simplify).filter(Boolean);
  const isName = (value: string) => {
    const simple = simplify(value);
    return simple !== "" && known.some((name) => name === simple || name.startsWith(simple) && simple.length >= 8);
  };
  return sections.map((section) => {
    const result = { ...section };
    if (result.title && isName(result.title)) delete result.title;
    // "**Small World Coffee** — Long tables..."
    const lead = result.text.match(/^([^:—–\n]{3,80}?)\s*(?::|—|–)\s*(?=\S)/);
    if (lead && isName(lead[1])) {
      const rest = result.text.slice(lead[0].length).replace(/^\*+\s*/, "");
      result.text = rest.charAt(0).toUpperCase() + rest.slice(1);
    }
    return result;
  });
}

function itemLine(section: ResultSection): string {
  const day = section.date
    ? new Date(`${section.date}T00:00:00Z`).toLocaleDateString("en-US", {
      weekday: "long",
      month: "long",
      day: "numeric",
      timeZone: "UTC",
    })
    : undefined;
  const when = [day, section.time].filter(Boolean).join(", ");
  const details = [when, section.place].filter(Boolean).join(" at ");
  return `• ${[`**${section.title}**`, details, section.text].filter(Boolean).join(" — ")}`;
}

/** Plain text version of the sections. */
export function sectionsToMessage(sections: ResultSection[]): string {
  let message = "";
  sections.forEach((section, index) => {
    let part: string;
    switch (section.kind) {
      case "item":
        part = itemLine(section);
        break;
      case "headline":
        // Older app versions drop an unpunctuated first line as a leftover title
        part = /[.!?…]$/.test(section.text) ? section.text : `${section.text}.`;
        break;
      case "copy":
        part = `${section.title ?? "Try sending"}: "${section.text}"`;
        break;
      default:
        part = section.title ? `**${section.title}:** ${section.text}` : section.text;
    }
    // Keep list items together: older widgets drop a first line followed by a blank one
    const isListRow = section.kind === "item" && sections[index - 1]?.kind === "item";
    message += index === 0 ? part : (isListRow ? "\n" : "\n\n") + part;
  });
  return message;
}

/** Turn a format_response tool call into the JSON stored as the result. */
export function buildResult(input: Record<string, unknown>, outputLength?: string): Record<string, unknown> {
  const { headline, detail, message, ...rest } = input;
  let sections = headline === undefined ? normalizeSections(input.sections) : shortSections({ headline, detail, message });
  const placeNames = [input.shortName, input.placeName].map((name) => clean(name)).filter(Boolean);
  if (placeNames.length > 0) {
    sections = removePlaceName(sections, placeNames);
  } else if (outputLength === "short") {
    sections = shorten(sections);
  }
  if (sections.length === 0) {
    throw new Error("Anthropic response unusable: no sections");
  }
  return { ...rest, sections, message: sectionsToMessage(sections) };
}
