import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { corsHeaders, jsonResponse } from "../_shared/cors.ts";
import { authorize, isValidImageBase64, readJsonObject, requirePost } from "../_shared/requestGuard.ts";
import { chatCompletion, OPENAI_CHAT_MODEL } from "../_shared/openai.ts";

const PROMPT_VERSION = 10;
const ANALYZE_MODEL = OPENAI_CHAT_MODEL;

const SYSTEM = `You are looking at a photo of food. Identify what is on the plate and estimate portions. The calorie and macro numbers you return are what the app saves. Do not leave them blank for the app to replace.

Return ONLY valid JSON:
{
  "label_detected": boolean,
  "items": string[],
  "line_items": [
    {
      "name": string,
      "quantity": number,
      "unit": "oz" | "g" | "cup" | "tbsp" | "tsp" | "ml" | "fl oz" | "slice" | "piece" | "serving",
      "preparation": "raw" | "cooked" | "unknown",
      "confidence": number,
      "calories": number,
      "protein_g": number,
      "carbs_g": number,
      "fat_g": number
    }
  ],
  "calories": number,
  "protein_g": number,
  "carbs_g": number,
  "fat_g": number,
  "confidence": number,
  "overall_confidence": number,
  "assumptions": string[]
}

Top-level calories / protein_g / carbs_g / fat_g are the sum of the line items. Each line item's calories are the total for that food's quantity, not a copy of the plate total and not per 100 g.

If ANY nutrition label, calories line, kcal, or Supplement Facts is visible:
- Set label_detected=true.
- Transcribe the EXACT printed per-serving Calories, Protein (g), Total Carbohydrate (g), Total Fat (g) into the top-level fields.
- 0-calorie and 5-calorie products are real. Do NOT replace a printed 5 with a typical-food guess.
- "<5" or "less than 5" calories → 5.
- 0g protein / carbs / fat is valid when that is what the label shows.
- Use gram amounts, never Daily Value percentages.
- Use the serving size printed on the label unless the user hint says they ate more/less.
- If the label prints kilojoules (kJ), divide by 4.184 and put kilocalories in calories. Never copy a kJ number into calories.
- Put the product name in items when the package shows one.

If there is no readable label (a plate, bowl, restaurant dish, homemade food):
- Set label_detected=false.
- One line_items row per distinct visible food, with quantity and unit.
- A nutrition-facts panel (calories, protein, fiber, carbs, fat, sugar) belongs to the food it describes. Those lines are not extra foods. Repeated calorie numbers are still one item. Copy printed numbers verbatim.
- calories, protein_g, carbs_g, and fat_g on a line item are the TOTAL for that row's quantity. Do not copy the whole-meal total onto every row.
- Meat and fish: estimate ounces or grams; set preparation to cooked or raw when it matters.
- Rice, grains, yogurt: estimate cups.
- Include oil, butter, sauce, cheese, or dressing as its OWN line item ONLY when you can see it or the user hint names it.
- If cooking fat is possible but not visible, mention it in assumptions. Do NOT invent a 1 tbsp oil line item and do NOT silently add 119 calories.
- Lower overall_confidence when portions are guessed.
- If it is a known restaurant item, name it clearly so the app can match published nutrition.

Never give medical advice.
If the user hint is a question or banter ("why are you yelling at me") and not a description of food in the photo, return items: [] and line_items: []. Never turn their sentence into a food name, and never substitute an unrelated packaged product.`;

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  const methodError = requirePost(req);
  if (methodError) return methodError;
  const authError = await authorize(req);
  if (authError) return authError;

  try {
    const parsedBody = await readJsonObject(req);
    if ("error" in parsedBody) return parsedBody.error;
    const { image_base64, user_hint, ocr_text } = parsedBody.body as {
      image_base64?: unknown;
      user_hint?: unknown;
      ocr_text?: unknown;
    };
    if (!image_base64) {
      return jsonResponse({ error: "image_base64 required" }, 400);
    }
    if (!isValidImageBase64(image_base64)) {
      return jsonResponse({ error: "image_base64 must be a base64 encoded image" }, 400);
    }
    const imageBase64 = String(image_base64).trim();

    const hint = user_hint ? `\nUser hint: ${user_hint}` : "";
    const ocr = typeof ocr_text === "string" && ocr_text.trim()
      ? `\nOn-device OCR (may be messy; trust the photo if they disagree):\n${ocr_text.trim().slice(0, 2500)}`
      : "";

    const content = await chatCompletion(
      [
        { role: "system", content: SYSTEM },
        {
          role: "user",
          content: [
            {
              type: "text",
              text: `Look at this photo and return nutrition JSON.${hint}${ocr}\nIf a label is readable, copy the printed numbers exactly. If it is a meal with no label, return line_items with foods, quantities, units, and the calories for each amount. Those numbers are saved as-is. prompt_version=${PROMPT_VERSION}`,
            },
            {
              type: "image_url",
              image_url: {
                url: imageBase64.startsWith("data:")
                  ? imageBase64
                  : `data:image/jpeg;base64,${imageBase64}`,
                detail: "high",
              },
            },
          ],
        },
      ],
      { model: ANALYZE_MODEL, json: true, temperature: 0, maxTokens: 800 },
    );

    const parsed = JSON.parse(content);
    const num = (value: unknown, fallback = 0): number => {
      if (typeof value === "number" && Number.isFinite(value)) return value;
      const n = parseFloat(String(value ?? "").replace(/[^\d.-]/g, ""));
      return Number.isFinite(n) ? n : fallback;
    };
    parsed.calories = Math.max(0, num(parsed.calories));
    parsed.protein_g = Math.max(0, num(parsed.protein_g));
    parsed.carbs_g = Math.max(0, num(parsed.carbs_g));
    parsed.fat_g = Math.max(0, num(parsed.fat_g));
    parsed.label_detected = Boolean(parsed.label_detected);
    if (!Array.isArray(parsed.items) || parsed.items.length === 0) {
      parsed.items = Array.isArray(parsed.line_items)
        ? parsed.line_items.map((item: { name?: string }) => item?.name).filter(Boolean)
        : ["Meal"];
      if (!parsed.items.length) parsed.items = ["Meal"];
    }
    if (!Array.isArray(parsed.line_items)) parsed.line_items = [];
    parsed.line_items = parsed.line_items.map((item: Record<string, unknown>) => ({
      ...item,
      calories: Math.max(0, num(item.calories)),
      protein_g: Math.max(0, num(item.protein_g)),
      carbs_g: Math.max(0, num(item.carbs_g)),
      fat_g: Math.max(0, num(item.fat_g)),
      quantity: item.quantity == null ? undefined : Math.max(0, num(item.quantity)),
    }));
    if (!Array.isArray(parsed.assumptions)) parsed.assumptions = [];
    parsed.overall_confidence = Math.min(1, Math.max(0, num(parsed.overall_confidence ?? parsed.confidence, 0.5)));
    parsed.confidence = parsed.overall_confidence;
    return jsonResponse(parsed);
  } catch (e) {
    console.error(e);
    return jsonResponse({ error: "Photo analysis failed" }, 502);
  }
});
