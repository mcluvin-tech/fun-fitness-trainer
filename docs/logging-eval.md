# Logging accuracy eval

This measures three estimators. It does not change how the app logs food.

Fixtures: `FunFitnessTrainer/FunFitnessTrainerTests/Fixtures/logging-eval.json` (25 meals).

- Arm A is today's client path: `TrainerService.commitsFoodLog` then `FoodAnalysisService.resolveFoodLog`, which is what `CoachChatView.sendUser` saves after refine. USDA and the branded catalog are contacted when that path contacts them. Under XCTest the staple shortcut still skips USDA for foods already in the bundled table, the same as a device on `DEMO_KEY`.
- Arm B is gpt-4o, temperature 0, JSON schema, no client overwrite.
- Arm C is arm B plus `scripts/logging-eval/staple-hints.json` pasted into the prompt. Those figures are copied from `StapleNutritionDatabase`. The script does not replace the model's numbers with them.

The normal test suite skips arm A. `testFixtureFileHasTwentyFiveMeals` only reads the fixture file.

## OpenAI key

Put the key in the environment for the scripts. Do not commit it.

```bash
export OPENAI_API_KEY=sk-...
```

The repo's example file is `supabase/.env.example` (`OPENAI_API_KEY=sk-your-key`). A local copy such as `supabase/.env.local` is the place for a real key if you already use one for the edge functions. You can load it without printing it:

```bash
set -a
source supabase/.env.local
set +a
```

Hosted functions read `OPENAI_API_KEY` from Supabase secrets (`supabase secrets set OPENAI_API_KEY=...`). That secret is not available to this script. Export it yourself.

## Mac commands

From the repo root. Simulator id `EB0BECE7-8BEC-44A1-8AD0-7B3262DD47A0`.

Arm A, this test only:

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

The test prints `EVAL_RESULT_JSON=` and the path. It reads `RUN_LOGGING_EVAL` and `TEST_RUNNER_RUN_LOGGING_EVAL`. xcodebuild forwards `TEST_RUNNER_*` into the test process. The result path is `LOGGING_EVAL_RESULT_PATH` or `TEST_RUNNER_LOGGING_EVAL_RESULT_PATH`. If neither is set, the file is in the simulator temp directory and the printed line is the path.

Arms B and C:

```bash
export OPENAI_API_KEY=sk-...
python3 scripts/logging-eval/run_llm_arms.py
```

That writes `scripts/logging-eval/out/arm-b.json` and `arm-c.json`.

Score:

```bash
python3 scripts/logging-eval/score_eval.py \
  --arm-a scripts/logging-eval/out/arm-a.json \
  --arm-b scripts/logging-eval/out/arm-b.json \
  --arm-c scripts/logging-eval/out/arm-c.json \
  --out docs/logging-eval-results.md
```

The default suite, without the flag, does not call the network for this eval:

```bash
xcodebuild test \
  -project FunFitnessTrainer/FunFitnessTrainer.xcodeproj \
  -scheme FunFitnessTrainer \
  -destination 'platform=iOS Simulator,id=EB0BECE7-8BEC-44A1-8AD0-7B3262DD47A0'
```
