# AI-first logging

Text and voice meals are estimated by `estimate-meal` (gpt-6-luna, JSON schema, reasoning effort none). The model id lives in `MealEstimateConfig.modelID` and is sent with the request. The same id is `OPENAI_CHAT_MODEL` in `supabase/functions/_shared/chatParams.ts`, used by `estimate-meal`, `analyze-food`, and `trainer-chat`. Photos stay on `analyze-food` with image detail high. The phone shrinks the photo to about 1600 px on the long edge before upload. The app saves those numbers. It does not replace them with the staple table, USDA, or a branded catalog row.

gpt-6-luna rejects `temperature` and `max_tokens`. Requests omit temperature and send `max_completion_tokens` plus `reasoning_effort: none`. A gpt-4o or gpt-4o-mini id skips reasoning effort and sends `max_tokens`, plus temperature when the caller set one, so those models still accept the body.

Stated calories and grams in the sentence overwrite the model, including when the number is not in the same clause as the food name.

If `estimate-meal` fails or the device has no backend, the bundled table is used and the row is marked `Offline estimate` at low confidence, so Today shows it as an estimate. There is no 242 kcal invented meal.

A named brand can add one catalog line to the prompt, with the label serving written out. The whole staple table is not pasted in.

Larry's chat reply does not rewrite the saved meal.

## Deploy

From the repo, with the Supabase CLI logged in and `OPENAI_API_KEY` already set as a function secret:

```bash
supabase functions deploy estimate-meal
supabase functions deploy analyze-food
supabase functions deploy trainer-chat
```

`analyze-food` is prompt version 10: its calorie numbers are what the app saves, and a line item must not copy the plate total. Deploy `trainer-chat` with the other two so Larry uses the same model. The trainer prompt text is unchanged.

After deploying, rerun arm A:

```bash
mkdir -p scripts/logging-eval/out
xcodebuild test \
  -project FunFitnessTrainer/FunFitnessTrainer.xcodeproj \
  -scheme FunFitnessTrainer \
  -destination 'platform=iOS Simulator,id=EB0BECE7-8BEC-44A1-8AD0-7B3262DD47A0' \
  -only-testing:FunFitnessTrainerTests/LoggingAccuracyEvalTests/testArmACurrentPipelineWritesResults \
  TEST_RUNNER_RUN_LOGGING_EVAL=1 \
  TEST_RUNNER_LOGGING_EVAL_RESULT_PATH="$PWD/scripts/logging-eval/out/arm-a.json"
```

On a device, say a plate the table used to split ("pad thai with chicken") and a stated calorie ("a protein bite, 100 calories"). The row should match the model, or 100 if you stated it, and should not show the estimate chip unless the phone is offline.
