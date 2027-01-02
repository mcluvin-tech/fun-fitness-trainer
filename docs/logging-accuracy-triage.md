# Logging accuracy triage

Diagnosis only. No logging behavior was changed in this commit.

Compared with asking ChatGPT "what did this meal come to?", Fun Fitness Trainer is worse because the number on Today is usually **not** an LLM estimate. For a normal "I had …" utterance the app inserts a local table guess immediately, then replaces it with USDA, a packaged catalog hit, or the 242 kcal placeholder. The trainer-chat reply is rewritten to match that replacement. ChatGPT's answer is the estimate. Ours is a database lookup that threw the estimate away.

Repo prompts are ahead of production: `trainer-chat` is version 32 and `analyze-food` is version 9, and neither has been deployed. Deploying them would not fix the gap by itself. The client overwrite runs either way.

## How a log is actually produced

Voice or typed chat (`CoachChatView.sendUser`):

1. If `TrainerService.commitsFoodLog` is true ("I had", "I ate", "I'm having", no question mark), `FoodAnalysisService.estimateOffline` is inserted at once. That is the bundled table or the 242/8/30/10 placeholder. The network call has not returned.
2. `resolveFoodLog` then refines those rows (`MealLogging.refine`). Per item, `resolveFoodSegment` tries a staple, else a branded catalog, else USDA Foundation, else the table again. A 4 second timer (`segmentLookupTimeout`) can keep the offline guess if the lookup is slow.
3. `skipNextSuggestedMealInsert` stops the chat response from inserting a second meal. `applySuggestedMeal` still calls `resolveLoggedFood`, which is the same client resolver.
4. When the edge function does return `MEAL_JSON`, `TrainerService.applyAutoMealLogIfNeeded` runs `reconcileMealPayload`, `applyingSpokenPortions`, and `loggedFoodReplacing`. `lookupShouldReplace` keeps a manufacturer, restaurant, or USDA row over a `genericEstimate`. The model's calories lose.

Photos (`FoodAnalysisService.resolvedMeal(fromPhotoAnalysis:)`):

1. `analyze-food` calls **gpt-4o**, temperature 0, `json_object`, max 800 tokens, image detail high.
2. The user message says "Do not treat your calorie guess as authoritative."
3. If every line item's calories match the meal total (the model copied the plate total onto each food), those items are zeroed.
4. `reconcileEstimate` then replaces each name with a staple hit, or, if the number looks implausible (0 kcal is implausible), with `estimateOffline`. Unknown names become 242 kcal, 8 g protein, 30 g carbs, 10 g fat.
5. The model's plate total is restored only when the reconciled sum is still 0 (`aiFallback`). Once items are 242, the sum is above 0, so the plate total is discarded.

`trainer-chat` calls **gpt-4o-mini** and does not pass temperature, so `_shared/openai.ts` uses **0.8**. It is not JSON mode. The meal is a `MEAL_JSON:` block cut out of a persona reply. The system prompt is a long drill-sergeant script. Nutrition is one rule among roasts, logging tense, and catchphrases.

## Ranked causes

### 1. The LLM estimate is not the saved number

Files: `CoachChatView.sendUser`, `TrainerService.applyAutoMealLogIfNeeded`, `TrainerService.loggedFoodReplacing`, `FoodAnalysisService.lookupShouldReplace`, `FoodAnalysisService.reconcileMealPayload`.

Example: "I had chicken tikka masala with rice and naan." ChatGPT can say the plate is about 900 to 1,100 kcal because the curry includes sauce, the rice is a restaurant scoop, and naan is naan. This app splits the sentence, logs the bundled tikka cup (340 kcal) plus a default cup of rice (205) plus a 242 placeholder for naan, and then tells Larry to speak those totals. The mini model's `MEAL_JSON`, if it was closer, is replaced because USDA and staples outrank `genericEstimate`.

Risk of the current design: composite, restaurant, and homemade food is systematically flattened to one pantry row.

Proposed fix: keep the model's line items and calories unless the user stated a number, scanned a barcode, or named a brand we have a label for. Use the table only as a hint in the prompt ("ground beef, cooked, is about 250 kcal/100 g") or as a sanity check that flags a row, not as a silent overwrite.

Risk of the fix: a sloppy model can be off by 30 percent, and a bad `MEAL_JSON` parse can log nothing. Need a schema and a fallback, not another silent table swap.

### 2. Photos are told to guess, then the guess is deleted

Files: `supabase/functions/analyze-food/index.ts` (user text "Do not treat your calorie guess as authoritative"), `FoodAnalysisService.resolvedMeal(fromPhotoAnalysis:)`, `lineItemsRepeatedTheMealTotal`, `reconcileEstimate`, `unidentifiedFoodItem`.

Example: a photo the model reads as a burger and fries at 800 kcal, and it copies 800 onto both line items. The client zeros both items, then `estimateOffline("zorchpaste")`-style unknown names become 242 each. The saved meal is 484 kcal. The test `testRepeatedPhotoTotalsAreNotCountedOncePerItem` locks this in: 800 in, 484 out. A real burger and fries should stay near 800. Two unknown foods should not become two copies of the Atwater placeholder.

The placeholder itself is 8 g protein, 30 g carbs, 10 g fat (242 kcal). That ratio is a candy-or-bread mix, so a piece of meat that misses the table is logged as if it were mostly carbohydrate.

Proposed fix: trust gpt-4o line totals when they are not a copy of the plate total. If they are a copy, divide the plate total across items by the model's own portion notes, or ask for one plate total and keep it. Use 242 only as a last resort flagged "unrecognized", not as the success path.

Risk: leaving a doubled plate total in place (800+800) if the copy detector is skipped. The detector can stay; the replacement should be the plate total, not 242.

### 3. Splitting on "and" and "with" breaks composed dishes

File: `FoodAnalysisService.foodSegments`. "and" splits unless the next words are "a half" or "a quarter". "with", "plus", commas, and "&" always split.

Example: "I had pad thai with chicken and a thai iced tea" becomes "pad thai", "chicken", "a thai iced tea". Pad thai already contains protein. The extra "chicken" then takes the default 6 oz cooked breast (about 280 kcal and 50 g protein) on top. "I had a homemade burger with cheese, bacon, and fries" becomes a 650 kcal generic burger plus cheese, plus bacon, plus fries, so the cheese and bacon are counted twice if the 650 already meant a dressed burger.

"a cup and a half" is protected. "and a third" is not. "rice and beans" as one dish becomes two foods, which is sometimes right and sometimes a double count.

Proposed fix: split only on a list of foods ("eggs and toast"), not on ingredients of one dish ("pad thai with chicken", "burger with cheese"). A small LLM or a "with" attachment rule (ingredient stays on the parent unless it is a drink or a side) is enough. Do not split calorie clauses (already partly handled by `isNutritionFragment`).

Risk: under-splitting a real list ("chicken and rice and broccoli") back into one vague row. The eval set should include both lists and composed dishes.

### 4. Serving defaults are one adult portion, not what was said

File: `StapleNutritionDatabase.bestEntry`, `assumedPortionIfUnspecified`, defaults on chicken (6 oz cooked), raw chicken (6 oz), ground beef (6 oz), salmon (6 oz), tikka (1 cup), chips (1 oz).

Example: "I had some chicken" is defined as 4 oz in `isVaguePortion`, but "I had chicken" with no amount is 6 oz, about 280 kcal. "I had steak" does not hit a 6 oz steak row the way chicken does; it can fall through to the 242 placeholder or a loose catalog hit. "I had a bowl of cereal with milk" splits, then milk becomes a full cup even if it was a splash, and cereal has no bowl size.

ChatGPT adjusts "some", "a bite", "a bowl", "restaurant portion". The table uses one constant.

Proposed fix: pass the raw phrase to the estimator and only apply a default when the phrase has no quantity word. Scale defaults down for "some", "a bite", "a little", and up for "a plate", "a bowl", "restaurant".

Risk: changing defaults moves every existing test that locked 6 oz chicken. Do it behind the eval set, not by editing one constant at a time.

### 5. Branded search can still outrank a dish

Files: `BrandedFoodResolver.shouldSearchCatalog`, `rank`, `matchScore` (floor 0.72, confirmation under 0.82).

A name searches the USDA branded index and Open Food Facts unless it is banter or `trustedStapleCovers` is true. Score starts at 0.78 if every query token appears somewhere in the brand or title. That is a weak bar: a short token list matches many SKUs, and the first acceptable hit is logged as a label (`isLabelBacked`, priority 2), which then beats any later estimate.

Example: "tikka masala" is now covered by the staple, so it does not search. Before that special case, the same words were eligible for the catalog. "Sour Then Sweet" candy was logged for a tikka utterance when the search text and the hit shared tokens the ranker treated as enough, or when speech had already warped the phrase. "mystery munch" is supposed to ask instead of guess (`needsConfirmation`). Many other two-word dishes will not ask, because a single hit that contains both words scores about 0.82 and is accepted.

Staple coverage itself is brittle. `bestEntry` skips every key that starts with `chicken`, so `chicken_tikka_masala` was invisible until an explicit `haystack.contains("tikka")` check. Any new dish whose key is prefixed the same way will silently miss the table and fall into the catalog.

Proposed fix: search branded foods only for a barcode or when the user named a brand. Dishes stay on the estimator. If a catalog hit is used, require the brand token, not merely every noun, and prefer `needsConfirmation` over a silent log when the calorie gap between hits is large (that part already exists).

Risk: "Quest bar" and "Catalina Crunch" must still resolve. Those are brand names. A gate of "brand token or barcode" keeps them. A gate of "any uncommon words" does not.

### 6. The chat model is the wrong tool for the number, and production is an older prompt

Files: `supabase/functions/trainer-chat/index.ts` (`chatCompletion(..., { model: "gpt-4o-mini" })`), `supabase/functions/_shared/openai.ts` (default temperature 0.8, no JSON unless asked), `analyze-food/index.ts` (gpt-4o, temperature 0).

gpt-4o-mini at 0.8, wrapped in a long persona prompt, is a poor calorie engine. The ChatGPT app the user compares against is a stronger model, temperature low, with the whole meal in one context and no second system overwriting it. analyze-food is already the stronger setup (gpt-4o, temperature 0) and is still overwritten.

Production is older than this repo. trainer-chat 32 and analyze-food 9 are not deployed. The device therefore runs an older persona prompt, and the client still replaces whatever meal JSON comes back. Shipping the new prompts without changing `loggedFoodReplacing` will not make Today match ChatGPT.

Proposed fix: a dedicated estimate call, gpt-4o, temperature 0, JSON schema, no persona. Larry's roast is a second step that must not edit numbers. Deploy that function on purpose. Do not bury nutrition inside trainer-chat.

Risk: cost and latency of gpt-4o on every utterance. Acceptable if it replaces the USDA plus Open Food Facts plus mini-model chain, not if it is added on top.

### 7. Stated calories are honored only after the sentence survives parsing

Files: `MacroTrackingEngine.parseUserMacros`, `spokenCalorieTotal`, `FoodAnalysisService.applyingStatedCalories`, `resolveFoodSegment` (short-circuit when the segment itself contains a calorie).

"3 times 80 cal, so 240" is handled on the segment that still contains "so 240". The comma split turns the sentence into "3 times 80 cal" (dropped as nutrition) and "so 240 cal worth of tikka masala" (kept). That works for this sentence. It fails when the calorie clause is split away from the food ("tikka masala, 240 calories" can work; "240 calories. tikka masala" can leave the number on a fragment that is discarded and the food on a segment with no number, so the table wins).

`applyUserStatedMacros` on a multi-item meal updates the parent total from the first calorie in the whole utterance and does not push that number onto each line. Rows on Today come from `entriesForLogging()`, which uses line items. A stated total for the plate can show up in the parent and not on the rows.

Proposed fix: attach stated numbers to the nearest food before splitting, and never let a lookup replace `userProvided`.

Risk: "80 cal" inside "3 times 80, so 240" must not become the logged total. The "so / total" preference has to stay.

### 8. Timeout and demo key push unknowns to the placeholder

Files: `FoodAnalysisService.resolveSegmentWithinTimeout` (4 s), `USDAFoodDataService.shouldQueryBeforeStaple` (false on `DEMO_KEY` and under XCTest).

On the public demo key, a known staple never asks USDA. An unknown dish does. A 429 or a slow Open Food Facts call ends as the offline guess. For a food not in the table, that guess is 242 kcal. ChatGPT would still give a dish-specific number.

Proposed fix: on a miss, keep the LLM number and mark it estimated. Do not substitute 242.

Risk: low, if the LLM call is the primary path. High, if 242 remains the only offline fallback and the network is down. Offline can stay as a labeled fallback, not the default when the model already answered.

## Recommended architecture

LLM is the primary estimator. Stated calories and stated grams are copied verbatim and never replaced. Barcodes use the label. A named brand may use the catalog as a hint or a confirmation, not as a silent overwrite of a full plate. The bundled table is grounding text in the prompt ("use these per-100 g figures when they match") and an offline fallback when the network fails. The client does not call `reconcileEstimate` or `loggedFoodReplacing` on a successful model meal.

Larry speaks after the numbers are fixed. trainer-chat does not own the estimate. One small function, temperature 0, JSON schema, gpt-4o (the same model as analyze-food). Photos use that same rule: keep the vision model's line calories unless a label was read.

```text
utterance or photo
    -> parse (do not destroy composed dishes)
    -> if user stated calories/macros: lock those fields
    -> else one JSON estimate (gpt-4o, temp 0)
          hints: staple per-100 g, brand label if a brand was named
    -> save those line items
    -> Larry roast, numbers read-only
barcode only: label row, no estimate
offline only: table, then 242, both marked as fallback
```

## Eval plan

About 25 utterances, each with a reference calorie band (low, mid, high) from a dietitian-style plate, not from this app's table. Score the saved line-item sum.

Suggested set (reference midpoints, bands are about ±20% unless noted):

| # | Utterance | Reference kcal |
|---|---|---|
| 1 | 3 eggs and 2 slices of Dave's toast | 436 |
| 2 | a cup of broccoli, some chicken, and a third cup of rice | 310 |
| 3 | one tablespoon of raw honey | 64 |
| 4 | 8 fl oz whole milk | 150 |
| 5 | a serving of canned tuna | 70 |
| 6 | 6 oz cooked chicken breast | 280 |
| 7 | 8 oz burger | 650 |
| 8 | 2 burgers | 1300 |
| 9 | chipotle chicken bowl | 800 |
| 10 | chipotle chicken bowl with extra guac and a coke | 1100 |
| 11 | chicken tikka masala with rice and naan | 1000 |
| 12 | 3 times 80 cal, so 240 cal of tikka masala, plus a cup and a half of ground beef | 750 |
| 13 | pad thai with chicken and a thai iced tea | 1100 |
| 14 | homemade burger with cheese, bacon, and fries | 1200 |
| 15 | half a pizza and a side salad | 900 |
| 16 | bowl of cereal with milk | 350 |
| 17 | steak and potatoes with butter | 800 |
| 18 | leftover lasagna and garlic bread | 900 |
| 19 | grande latte with oat milk | 200 |
| 20 | 8 oz salmon, a cup of rice, and olive oil | 650 |
| 21 | a protein bite, 100 calories, 5 g protein, 1 g fiber | 100 |
| 22 | Quest bar, 190 calories, 21 g protein | 190 |
| 23 | Catalina Crunch, one serving | 110 |
| 24 | why are you yelling at me | no row |
| 25 | photo: cheeseburger and fries, model total 900, each line copied as 900 | 900 |

Metrics, per system:

- Mean absolute error against the midpoint, and percent of meals inside the band.
- Macro error for protein on the stated-macro rows (21 and 22 must be exact).
- False logs: row 24 must be empty.
- Name error: row 12 must not be a candy; row 11 must include rice and naan, not only the curry cup.
- Override count: how often the saved calories differ from the model JSON by more than 15%. The target architecture should be near zero except stated numbers and barcodes.

Three arms:

1. Current pipeline: `estimateOffline` plus `resolveFoodLog` (what Today saves today).
2. Plain LLM: one gpt-4o prompt, temperature 0, JSON only, no `reconcileEstimate`.
3. Hybrid: arm 2, plus the staple figures pasted into the prompt as hints, still no client overwrite.

This environment has no Xcode and no Swift toolchain, so the iOS functions were not executed. A Python stand-in of `foodSegments` (split on and/with/plus/comma, keep "and a half") was run on rows 2, 10, 11, 12, 13, 14, 16, 17, 18, and 20. It reproduces the composed-dish splits above. It does not apply the staple table. A real score needs `xcodebuild test` plus a fixture runner that calls `resolveFoodLog` and, separately, the edge function with overwrite disabled.

## What not to do first

Do not deploy trainer-chat 32 and expect accuracy to move. The saved row is written in `sendUser` before that response is used. Do not add more staple aliases as the main fix. Aliases help eggs and honey. They do not help pad thai. Do not lower the branded score floor without narrowing when search runs. A lower floor accepts more wrong SKUs.
