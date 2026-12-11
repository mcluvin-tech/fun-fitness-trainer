/** Chat model for estimate-meal, analyze-food, and trainer-chat. */
export const OPENAI_CHAT_MODEL = "gpt-6-luna";

export type ReasoningEffort = "none" | "low" | "medium" | "high";

export type ChatRequestOptions = {
  model?: string;
  json?: boolean;
  responseFormat?: Record<string, unknown>;
  /** Sent only for models that allow a non-default temperature. gpt-6-luna does not. */
  temperature?: number;
  maxTokens?: number;
  /** Sent only for models that accept it. Defaults to none when the model supports it. */
  reasoningEffort?: ReasoningEffort;
};

/** gpt-6 and Luna accept reasoning_effort. gpt-4o and gpt-4o-mini reject it. */
export function modelSupportsReasoningEffort(model: string): boolean {
  const id = model.trim().toLowerCase();
  if (id.startsWith("gpt-4") || id.startsWith("gpt-3") || id.startsWith("chatgpt-4")) {
    return false;
  }
  return id.startsWith("gpt-6") || id.includes("luna");
}

/** gpt-6-luna only allows the default temperature of 1. Older chat models still accept a value. */
export function modelAllowsCustomTemperature(model: string): boolean {
  const id = model.trim().toLowerCase();
  return !(id.startsWith("gpt-6") || id.includes("luna"));
}

/** gpt-6-luna rejects max_tokens. gpt-4o still expects that field. */
export function completionTokenField(model: string): "max_completion_tokens" | "max_tokens" {
  return modelAllowsCustomTemperature(model) ? "max_tokens" : "max_completion_tokens";
}

export function chatRequestBody(
  messages: { role: string; content: string | unknown[] }[],
  options: ChatRequestOptions = {},
): Record<string, unknown> {
  const model = options.model?.trim() || OPENAI_CHAT_MODEL;
  const body: Record<string, unknown> = { model, messages };
  if (options.responseFormat) {
    body.response_format = options.responseFormat;
  } else if (options.json) {
    body.response_format = { type: "json_object" };
  }
  if (options.maxTokens != null) {
    body[completionTokenField(model)] = options.maxTokens;
  }
  if (options.temperature != null && modelAllowsCustomTemperature(model)) {
    body.temperature = options.temperature;
  }
  if (modelSupportsReasoningEffort(model)) {
    body.reasoning_effort = options.reasoningEffort ?? "none";
  }
  return body;
}
