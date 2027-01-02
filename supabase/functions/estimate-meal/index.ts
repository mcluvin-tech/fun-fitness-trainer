import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { chatRequestBody, OPENAI_CHAT_MODEL } from "../_shared/chatParams.ts";
import { DRINK_LOGGING_RULES, correctSpiritEstimate, standaloneSpiritEstimate } from "../_shared/alcoholLogging.ts";
import { corsHeaders, jsonResponse } from "../_shared/cors.ts";
import { authorize, readJsonObject, requirePost } from "../_shared/requestGuard.ts";

const PROMPT_VERSION = 2;
/** Same id as MealEstimateConfig.modelID and OPENAI_CHAT_MODEL. */
export const ESTIMATE_MODEL = OPENAI_CHAT_MODEL;

const SYSTEM = `You estimate calories and macros for one meal description.
Return JSON only.
If the text is not food the person ate (a question, banter, or "why are you yelling at me"), return items: [] and zeros.
If they state calories or grams, copy those numbers exactly onto that food.
Each item's calories, protein_g, carbs_g, and fat_g are the total for the amount they ate, not per 100 g.
quantity and unit describe that amount (for example 1.5 cup, 6 oz, 1 serving).
The top-level calories, protein_g, carbs_g, and fat_g are the sum of the items.
Do not invent a packaged product that does not match their words.
A brand hint, when present, is one product's label per serving. Use it only for that product and scale it to the amount they ate. Do not apply it to the rest of the plate.
${DRINK_LOGGING_RULES}`;

const SCHEMA = {
  type: "object",
  additionalProperties: false,
  properties: {
    items: {
      type: "array",
      items: {
        type: "object",
        additionalProperties: false,
        properties: {
          name: { type: "string" },
          quantity: { type: "number" },
          unit: { type: "string" },
          calories: { type: "number" },
          protein_g: { type: "number" },
          carbs_g: { type: "number" },
          fat_g: { type: "number" },
        },
        required: ["name", "quantity", "unit", "calories", "protein_g", "carbs_g", "fat_g"],
      },
    },
    calories: { type: "number" },
    protein_g: { type: "number" },
    carbs_g: { type: "number" },
    fat_g: { type: "number" },
  },
  required: ["items", "calories", "protein_g", "carbs_g", "fat_g"],
};

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  const methodError = requirePost(req);
  if (methodError) return methodError;
  const authError = await authorize(req);
  if (authError) return authError;

  try {
    const apiKey = Deno.env.get("OPENAI_API_KEY");
    if (!apiKey) {
      return jsonResponse({ error: "OPENAI_API_KEY is not configured" }, 500);
    }
    const parsedBody = await readJsonObject(req);
    if ("error" in parsedBody) return parsedBody.error;
    const body = parsedBody.body;
    const utterance = String(body.utterance ?? "").trim();
    if (!utterance) {
      return jsonResponse({ error: "utterance required" }, 400);
    }
    // The model is fixed on the server. A client-supplied body.model is ignored.
    const model = ESTIMATE_MODEL;
    const hint = typeof body.brand_hint === "string" ? body.brand_hint.trim() : "";
    const system = hint ? `${SYSTEM}\n\nBrand hint:\n${hint}` : SYSTEM;
    const standalone = standaloneSpiritEstimate(utterance);
    if (standalone) {
      return jsonResponse({ ...standalone, prompt_version: PROMPT_VERSION, model });
    }

    const openAI = await fetch("https://api.openai.com/v1/chat/completions", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${apiKey}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify(chatRequestBody(
        [
          { role: "system", content: system },
          { role: "user", content: utterance },
        ],
        {
          model,
          maxTokens: 800,
          temperature: 0,
          responseFormat: {
            type: "json_schema",
            json_schema: { name: "meal_estimate", strict: true, schema: SCHEMA },
          },
        },
      )),
    });
    if (!openAI.ok) {
      console.error("estimate-meal upstream error", openAI.status, await openAI.text());
      return jsonResponse({ error: "Meal estimate failed" }, 502);
    }
    const data = await openAI.json();
    const content = data.choices?.[0]?.message?.content;
    if (typeof content !== "string") {
      return jsonResponse({ error: "Empty model response" }, 502);
    }
    const estimate = correctSpiritEstimate(JSON.parse(content), utterance);
    estimate.prompt_version = PROMPT_VERSION;
    estimate.model = model;
    return jsonResponse(estimate);
  } catch (e) {
    console.error(e);
    return jsonResponse({ error: "Meal estimate failed" }, 500);
  }
});
