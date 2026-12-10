import { chatRequestBody, type ChatRequestOptions } from "./chatParams.ts";

export {
  OPENAI_CHAT_MODEL,
  chatRequestBody,
  completionTokenField,
  modelAllowsCustomTemperature,
  modelSupportsReasoningEffort,
} from "./chatParams.ts";
export type { ChatRequestOptions, ReasoningEffort } from "./chatParams.ts";

function openAIKey(): string {
  const key = Deno.env.get("OPENAI_API_KEY");
  if (!key) {
    throw new Error("OPENAI_API_KEY is not configured");
  }
  return key;
}

export function requireOpenAI(): string {
  return openAIKey();
}

export async function chatCompletion(
  messages: { role: string; content: string | unknown[] }[],
  options: ChatRequestOptions = {},
): Promise<string> {
  const res = await fetch("https://api.openai.com/v1/chat/completions", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${openAIKey()}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify(chatRequestBody(messages, options)),
  });

  if (!res.ok) {
    const err = await res.text();
    throw new Error(`OpenAI error: ${res.status} ${err}`);
  }

  const data = await res.json();
  return data.choices[0].message.content as string;
}
