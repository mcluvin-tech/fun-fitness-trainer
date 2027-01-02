// Deterministic nutrition for generic spirits mixed with zero-calorie soda.
type Item = Record<string, any>;

export const DRINK_LOGGING_RULES = `Quantity and alcohol logging rules:
- Alcoholic drinks are consumables. Always log them when the person says they already drank them or are drinking them now, even if you also roast the choice. A mixed drink list must include every drink and every food.
- Apply every natural-language quantity to the item it describes: "three eggs", "3 eggs", "2x pizza", "pizza x2", "a couple (of) beers" = 2, "a pair of" = 2, "a few" = 3, "half a glass" = 0.5. Multiply both calories and macros by that quantity exactly once. Set quantity to the stated amount and return ONE item per distinct food or drink, with totals for the whole amount.
- Alcohol has about 7 kcal per gram. Calories = protein x 4 + carbohydrates x 4 + fat x 9 + alcohol x 7, so never calculate alcohol calories from protein, carbs, and fat alone. Keep the label or reference calorie total when those macros are zero.
- One standard vodka soda (also vodka and soda, vodka with club soda or seltzer) is 1.5 fl oz of 80-proof vodka plus club soda: 97 kcal, 0 g protein, 0 g carbs, 0 g fat. Three vodka sodas = 291 kcal. A double uses two shots (194 kcal). The same applies to gin, tequila, rum, or whiskey mixed with plain soda water or diet soda.
- Unspecified regular beer: 12 fl oz, about 153 kcal, 2 g protein, 13 g carbs, 0 g fat. Light beer: 12 fl oz, about 103 kcal. A glass of wine: 5 fl oz, about 125 kcal, 0 g protein, 4 g carbs, 0 g fat.
- For a generic alcoholic drink, ignore a catalog hint for a canned or branded product unless the person named that brand or product. User-stated nutrition and labels for products the person actually named still take priority.`;

const NUMBERS: Record<string, number> = {
  one: 1, two: 2, three: 3, four: 4, five: 5, six: 6, seven: 7, eight: 8, nine: 9, ten: 10,
  eleven: 11, twelve: 12, thirteen: 13, fourteen: 14, fifteen: 15, sixteen: 16,
  seventeen: 17, eighteen: 18, nineteen: 19, twenty: 20,
  half: 0.5, "a half": 0.5, "half a": 0.5, "half of a": 0.5,
  "a couple": 2, "a couple of": 2, "couple": 2, "couple of": 2,
  "a pair of": 2, "a few": 3, "a few of": 3,
  "a": 1, "an": 1, "another": 1,
  "one and a half": 1.5, "two and a half": 2.5,
};
const escape = (s: string) => s;
const NUMBER = `(?:\\d+\\s*/\\s*\\d+|\\d+(?:\\.\\d+)?|` +
  Object.keys(NUMBERS).sort((a, b) => b.length - a.length).map(escape).join("|") + ")";

const SPIRITS = "vodka|tequila|whiskey|whisky|bourbon|gin|rum";
const MIXER = "(?:club sodas?|soda waters?|diet sodas?|diet cokes?|sparkling water|seltzer waters?|seltzers?|sodas?|waters?)";
const COCKTAIL = new RegExp(
  `^(?:(${NUMBER})\\s*(?:(?:x|×)\\s*|times\\s+)?)?(?:(single|double|triple)s?\\s+)?(?:(?:glasses|glass|servings|serving|drinks|drink)\\s+of\\s+)?(?:(single|double|triple)s?\\s+)?(${SPIRITS})s?\\s+(?:(?:and|with|n)\\s+)?(club sodas?|soda waters?|diet sodas?|diet cokes?|sparkling water|seltzer waters?|seltzers?|sodas?|waters?)(?:\\s+with\\s+(?:a\\s+)?(?:lime|lemon|ice)(?:\\s+(?:wedge|slice))?)?(?:\\s+(?:x|×)\\s*(${NUMBER})|\\s+(${NUMBER})\\s*(?:x|×|times))?$`,
  "i",
);

export type SpiritSoda = {
  name: string;
  spirit: string;
  quantity: number;
  unit: string;
  calories: number;
  protein_g: number;
  carbs_g: number;
  fat_g: number;
};

function amount(value: string | undefined): number {
  if (!value) return 1;
  const v = value.trim().toLowerCase();
  if (v in NUMBERS) return NUMBERS[v];
  if (v.includes("/")) {
    const [a, b] = v.split("/").map(Number);
    return b ? a / b : NaN;
  }
  return Number(v);
}

function normalize(text: string): string {
  return text.toLowerCase().replace(/[’']/g, "'").replace(/-/g, " ")
    .replace(/\s+/g, " ").trim();
}

const CONSUMPTION = /^(?:i\s+|i\s+also\s+|also\s+|i\s+just\s+|just\s+|i've\s+|i\s+already\s+|already\s+)?(?:had|ate|drank|have had)\b|^(?:i've|i have)\s+(?:had|been drinking)\b|^(?:i'm|i am|im)\s+(?:having|drinking)\b|^(?:please\s+)?log\b/;

function cleanSegment(raw: string): { text: string; consumed: boolean } {
  let text = normalize(raw).replace(/[.!]+$/, "").trim();
  let consumed = false;
  for (let i = 0; i < 6; i++) {
    const before = text;
    text = text.replace(/^(?:hey\s+)?larry[,]?\s+/, "");
    text = text.replace(/^(?:today|tonight|last night|also)\s+/, "");
    const m = text.match(CONSUMPTION);
    if (m && m[0].length > 0) {
      // "had" is included; do not strip a future phrase.
      consumed = true;
      text = text.slice(m[0].length).trim();
    } else {
      text = text.replace(/^(?:i\s+)?(?:just\s+)?(?:finished|ordered and drank)\s+/, () => {
        consumed = true;
        return "";
      });
    }
    if (text === before) break;
  }
  text = text.replace(/\s+(?:today|tonight|last night|earlier|just now|this evening|this afternoon|for dinner|at the bar|please)$/g, "");
  text = text.replace(/\s+(?:today|tonight|last night|earlier|just now)$/g, "");
  return { text: text.trim(), consumed };
}

function parseCountPrefix(text: string): string {
  // Also accept "x2 vodka soda".
  return text.replace(/^(?:x|×)\s*(\d+(?:\.\d+)?)\s+/, "$1 ");
}

export function parseSpiritSodas(text: string): {
  drinks: SpiritSoda[];
  onlyDrinks: boolean;
  consumed: boolean;
} {
  const empty = { drinks: [], onlyDrinks: false, consumed: false };
  if (!text || text.includes("?")) return empty;
  let normalized = normalize(text);
  normalized = normalized.replace(/^(?:(?:hey|ok|okay|yo)\s+)?larry[,!]?\s+/, "");
  if (/\b(?:calories?|cals?|kcal|kj|protein|carbs?|carbohydrates?|fat|grams?)\b/.test(normalized)) return empty;
  if (/\b(?:actually|correction|instead|not|never|didn't|did not|haven't|won't|should|thinking|planning|might|wanna|want to|going to|gonna|will)\b/.test(normalized)) return empty;

  // Keep cocktail names such as "vodka and soda" together when splitting food lists.
  normalized = normalized.replace(
    new RegExp(`\\b(${SPIRITS})s?\\s+(?:and|&|with|n)\\s+(?=${MIXER}\\b)`, "g"),
    "$1 ",
  );
  const segments = normalized.split(/\s*(?:,|;|\+|\.|!|\band\b|\bplus\b)\s*/).map(s => s.trim()).filter(Boolean);
  const drinks: SpiritSoda[] = [];
  let other = 0;
  let consumed = false;
  for (const segment of segments) {
    const cleaned = cleanSegment(segment);
    consumed = consumed || cleaned.consumed;
    const m = parseCountPrefix(cleaned.text).match(COCKTAIL);
    if (!m) {
      other++;
      continue;
    }
    const leading = m[1];
    const trailing = m[6] ?? m[7];
    if (leading && trailing) return empty;
    const quantity = amount(leading ?? trailing);
    if (!Number.isFinite(quantity) || quantity <= 0 || quantity > 30) return empty;
    const strength = m[2] ?? m[3] ?? "single";
    if (m[2] && m[3]) return empty;
    const shots = strength === "triple" ? 3 : strength === "double" ? 2 : 1;
    const spirit = m[4].toLowerCase();
    const title = strength === "single" ? spirit[0].toUpperCase() + spirit.slice(1) : spirit;
    const existing = drinks.find(d => d.spirit === spirit && shots === 1 && !/^(Double|Triple) /.test(d.name));
    if (existing) {
      existing.quantity += quantity;
      existing.calories += 97 * quantity;
      existing.unit = existing.quantity === 1 ? "drink" : "drinks";
      continue;
    }
    drinks.push({
      name: `${strength === "single" ? "" : strength === "double" ? "Double " : "Triple "}${title} soda`,
      spirit,
      quantity,
      unit: quantity === 1 ? "drink" : "drinks",
      calories: Math.round(97 * quantity * shots * 10) / 10,
      protein_g: 0,
      carbs_g: 0,
      fat_g: 0,
    });
  }
  return { drinks, onlyDrinks: drinks.length > 0 && other === 0, consumed };
}

const FIELDS = ["calories", "protein_g", "carbs_g", "fat_g"] as const;

function totals(items: Item[]): Record<string, number> {
  const out: Record<string, number> = {};
  for (const f of FIELDS) {
    out[f] = Math.round(items.reduce((sum, item) => sum + (Number(item[f]) || 0), 0) * 100) / 100;
  }
  return out;
}

function merge(items: Item[], drinks: SpiritSoda[], text: string, chat: boolean): Item[] {
  let result = [...items];
  for (let index = 0; index < drinks.length; index++) {
    const d = drinks[index];
    if (drinks.filter(x => x.spirit === d.spirit).length > 1) continue;
    const spiritRe = new RegExp(`\\b${d.spirit}s?\\b`, "i");
    const matchesCocktail = (rawName: string): boolean => {
      const name = normalize(rawName);
      const match = name.match(spiritRe);
      if (!match || match.index === undefined) return false;
      const prefix = name.slice(0, match.index).trim();
      const suffix = name.slice(match.index + match[0].length).trim();
      const prefixWords = prefix.split(/[\s()]+/).filter(Boolean);
      const allowedPrefix = (w: string) =>
        w in NUMBERS || /^\d+(?:\.\d+)?x?$/.test(w) ||
        ["a", "an", "of", "few", "couple", "pair", "single", "double", "triple", "glass", "glasses", "drink", "drinks", "serving", "servings", "standard", "shot", "shots", "half"].includes(w);
      const prefixOk = prefixWords.every(allowedPrefix);
      const suffixOk = /^(?:(?:and|&|with)\s+)?(?:club sodas?|soda water|diet sodas?|diet cokes?|sparkling waters?|seltzers?(?: water)?|sodas?|water)?(?:\s+with\s+(?:lime|lemon|ice))?(?:\s*\((?:single|double|triple)\))?(?:\s*(?:x|×)?\s*\d+(?:\.\d+)?(?:\s*drinks?)?)?$/.test(suffix);
      return prefixOk && suffixOk;
    };
        // If the user also named another product containing this spirit, leave the model's interpretation.
    const occurrences = (normalize(text).match(new RegExp(`\\b${d.spirit}s?\\b`, "g")) ?? []).length;
    if (occurrences > 1 && drinks.filter(x => x.spirit === d.spirit).length === 1) {
      continue;
    }
    // If the model used an unrecognized name for this spirit, do not append a duplicate.
    if (result.some(item => spiritRe.test(String(item?.name ?? "")) && !matchesCocktail(String(item?.name ?? "")))) {
      continue;
    }
    let first = -1;
    const next: Item[] = [];
    for (const item of result) {
      const name = String(item?.name ?? "").trim();
      if (matchesCocktail(name)) {
        if (first < 0) first = next.length;
        continue;
      }
      next.push(item);
    }
    const userHasSeparateMixer = normalize(text)
      .replace(new RegExp(`\\b(${SPIRITS})s?\\s+(?:(?:and|&|with|n)\\s+)?(?:${MIXER})s?\\b`, "g"), "$1 cocktail")
      .match(new RegExp(`\\b(?:${MIXER})s?\\b`));
    let filtered = next;
    if (!userHasSeparateMixer) {
      filtered = [];
      next.forEach((item, i) => {
        if (/^(?:club soda|soda water|seltzer(?: water)?|soda|water|sparkling water)$/i.test(String(item?.name ?? "").trim())) {
          if (first > i) first--;
          return;
        }
        filtered.push(item);
      });
    }
    const replacement: Item = {
      name: d.name,
      calories: d.calories,
      protein_g: d.protein_g,
      carbs_g: d.carbs_g,
      fat_g: d.fat_g,
      quantity: d.quantity,
      unit: d.unit,
    };
    if (chat && d.quantity !== 1) {
      replacement.name = `${Number.isInteger(d.quantity) ? d.quantity : Number(d.quantity.toFixed(2))} ${d.name}s`;
    }
    if (first < 0) filtered.push(replacement);
    else filtered.splice(first, 0, replacement);
    result = filtered;
  }
  return result;
}

export function standaloneSpiritEstimate(text: string): Item | null {
  const parsed = parseSpiritSodas(text);
  if (!parsed.onlyDrinks) return null;
  const items = parsed.drinks.map(({ spirit: _spirit, ...item }) => item);
  return { items, ...totals(items) };
}

export function correctSpiritEstimate(estimate: Item, text: string): Item {
  const parsed = parseSpiritSodas(text);
  if (!parsed.drinks.length || !Array.isArray(estimate?.items)) return estimate;
  // Preserve the model's decision that a non-explicit utterance is not food.
  if (estimate.items.length === 0 && !parsed.consumed) return estimate;
  const items = merge(estimate.items, parsed.drinks, text, false);
  return { ...estimate, items, ...totals(items) };
}

export function correctSpiritChat(
  meal: unknown,
  text: string,
  allowCreate: boolean,
): { meal: unknown; changed: boolean; reply?: string } {
  const parsed = parseSpiritSodas(text);
  if (!parsed.drinks.length) return { meal, changed: false };
  const exists = meal !== null && typeof meal === "object" && !Array.isArray(meal);
  if (!exists && !(allowCreate && parsed.consumed && parsed.onlyDrinks)) return { meal, changed: false };
  let originalItems: Item[];
  const original = (exists ? meal : {}) as Item;
  if (parsed.onlyDrinks) {
    originalItems = [];
  } else if (Array.isArray(original.line_items) && original.line_items.length) {
    originalItems = original.line_items;
  } else {
    // Without structured items, avoid replacing a mixed meal we cannot safely split.
    return { meal, changed: false };
  }
  const lineItems = merge(originalItems, parsed.drinks, text, true);
  const corrected: Item = {
    ...original,
    name: lineItems.length === 1 ? lineItems[0].name : (original.name === "Meal" ? "Meal" : "Meal"),
    ...totals(lineItems),
    line_items: lineItems,
    quantity: lineItems.length === 1 ? (lineItems[0].quantity ?? 1) : 1,
    unit: lineItems.length === 1 ? (lineItems[0].unit ?? "serving") : "serving",
  };
  if (lineItems.length > 1 && original.name) corrected.name = "Meal";
  const originalTotal = FIELDS.map(f => Number(original[f]) || 0);
  const newTotal = FIELDS.map(f => Number(corrected[f]) || 0);
  const sameTotals = originalTotal.every((v, i) => Math.abs(v - newTotal[i]) < 1.5);
  // Consolidate repeated drink rows even when the original totals were correct.
  return {
    meal: corrected,
    changed: !exists || !sameTotals,
    reply: !exists || !sameTotals
      ? `Logged ${lineItems.map(i => i.name).join(", ")}. About ${Math.round(corrected.calories)} calories, ${corrected.protein_g} grams protein, ${corrected.carbs_g} grams carbs, and ${corrected.fat_g} grams fat. Booze still counts, genius.`
      : undefined,
  };
}
