/**
 * Trigger evaluation engine
 * Determines if an experience should run based on its trigger configuration
 */

import {
  TriggerConfig,
  TriggerContext,
  IntervalTriggerConfig,
  TimeTriggerConfig,
  WeatherTriggerConfig,
  LocationChangeTriggerConfig,
} from "../models/types";

export class TriggerEngine {
  /**
   * Evaluate if a trigger condition is met
   */
  shouldTrigger(
    config: TriggerConfig,
    context: TriggerContext
  ): boolean {
    switch (config.type) {
      case "interval":
        return this.evaluateIntervalTrigger(config, context);
      case "time":
        return this.evaluateTimeTrigger(config, context);
      case "weather":
        return this.evaluateWeatherTrigger(config, context);
      case "location_change":
        return this.evaluateLocationChangeTrigger(config, context);
      default:
        console.warn(`Unknown trigger type: ${(config as TriggerConfig).type}`);
        return false;
    }
  }

  /**
   * Interval trigger: run every N minutes
   */
  private evaluateIntervalTrigger(
    config: IntervalTriggerConfig,
    context: TriggerContext
  ): boolean {
    // If never run before, trigger immediately
    if (!context.lastRunTime) {
      return true;
    }

    const intervalMs = config.intervalMinutes * 60 * 1000;
    const timeSinceLastRun =
      context.currentTime.getTime() - context.lastRunTime.getTime();

    return timeSinceLastRun >= intervalMs;
  }

  /**
   * Time trigger: run at specific times (cron-like)
   * Simplified implementation - checks if we're within the trigger window
   */
  private evaluateTimeTrigger(
    config: TimeTriggerConfig,
    context: TriggerContext
  ): boolean {
    // Parse simple cron format: "minute hour * * *"
    // For MVP, support: "0 7 * * *" (7:00 AM daily)
    const parts = config.cronExpression.split(" ");
    if (parts.length < 2) {
      console.warn(`Invalid cron expression: ${config.cronExpression}`);
      return false;
    }

    const targetMinute = parseInt(parts[0], 10);
    const targetHour = parseInt(parts[1], 10);

    // Get current time in the user's timezone
    const now = context.currentTime;
    const currentHour = now.getHours();
    const currentMinute = now.getMinutes();

    // Check if we're at the target time (within a 1-minute window)
    const isTargetTime =
      currentHour === targetHour && currentMinute === targetMinute;

    if (!isTargetTime) {
      return false;
    }

    // Ensure we haven't already run in this minute
    if (context.lastRunTime) {
      const lastRunMinute = context.lastRunTime.getMinutes();
      const lastRunHour = context.lastRunTime.getHours();
      const sameDay =
        context.lastRunTime.toDateString() === now.toDateString();

      if (
        sameDay &&
        lastRunHour === targetHour &&
        lastRunMinute === targetMinute
      ) {
        return false; // Already ran this trigger window
      }
    }

    return true;
  }

  /**
   * Weather trigger: run when weather condition is met
   */
  private evaluateWeatherTrigger(
    config: WeatherTriggerConfig,
    context: TriggerContext
  ): boolean {
    if (!context.weatherData) {
      // No weather data available, skip
      return false;
    }

    const current = context.weatherData.condition;
    const previous = context.previousWeatherCondition;

    if (config.condition === "any_change") {
      // The first reading is only a baseline
      return previous !== undefined && previous !== current;
    }

    // Fire when the condition starts, not on every check while it lasts
    return (
      this.matchesWeather(config.condition, current) &&
      !(previous !== undefined && this.matchesWeather(config.condition, previous))
    );
  }

  private matchesWeather(
    wanted: WeatherTriggerConfig["condition"],
    description: string
  ): boolean {
    const text = description.toLowerCase();
    switch (wanted) {
      case "rain":
        return ["rain", "drizzle", "shower", "thunderstorm"].some((w) => text.includes(w)) &&
          !text.includes("snow");
      case "snow":
        return text.includes("snow") || text.includes("sleet");
      case "clear":
        return text.includes("clear") || text.includes("sunny");
      case "cloudy":
        return text.includes("cloud") || text.includes("overcast");
      default:
        return false;
    }
  }

  /**
   * Location change trigger: fire when user has moved beyond the threshold
   */
  private evaluateLocationChangeTrigger(
    _config: LocationChangeTriggerConfig,
    context: TriggerContext
  ): boolean {
    return context.locationChanged === true;
  }

  /**
   * Get the next expected trigger time for an experience
   * Useful for UI display
   */
  getNextTriggerTime(
    config: TriggerConfig,
    lastRunTime?: Date
  ): Date | null {
    const now = new Date();

    switch (config.type) {
      case "interval": {
        const baseTime = lastRunTime ?? now;
        return new Date(
          baseTime.getTime() + config.intervalMinutes * 60 * 1000
        );
      }
      case "time": {
        // Parse cron and calculate next occurrence
        const parts = config.cronExpression.split(" ");
        if (parts.length < 2) return null;

        const targetMinute = parseInt(parts[0], 10);
        const targetHour = parseInt(parts[1], 10);

        const next = new Date(now);
        next.setHours(targetHour, targetMinute, 0, 0);

        // If target time has passed today, move to tomorrow
        if (next <= now) {
          next.setDate(next.getDate() + 1);
        }

        return next;
      }
      case "weather":
      case "location_change":
        // Condition-based triggers have no predictable next time
        return null;
      default:
        return null;
    }
  }
}

// Singleton instance
export const triggerEngine = new TriggerEngine();
