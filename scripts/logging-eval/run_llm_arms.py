#!/usr/bin/env python3
"""Arms B and C: gpt-4o, temperature 0, JSON only. No client overwrite.

Arm B is the meal text alone. Arm C adds scripts/logging-eval/staple-hints.json
to the prompt as density hints. The model numbers are saved as returned.

OPENAI_API_KEY must be in the environment. See docs/logging-eval.md.
Never commit a key.
"""

import json
import os
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
FIXTURES = ROOT / "FunFitnessTrainer/FunFitnessTrainerTests/Fixtures/logging-eval.json"
HINTS = Path(__file__).resolve().parent / "staple-hints.json"
OUT = Path(__file__).resolve().parent / "out"
MODEL = "gpt-4o"

SCHEMA = {
    "type": "object",
    "additionalProperties": False,
    "properties": {
        "items": {
            "type": "array",
            "items": {
                "type": "object",
                "additionalProperties": False,
                "properties": {
                    "name": {"type": "string"},
                    "calories": {"type": "number"},
                    "protein_g": {"type": "number"},
                    "carbs_g": {"type": "number"},
                    "fat_g": {"type": "number"},
                },
                "required": ["name", "calories", "protein_g", "carbs_g", "fat_g"],
            },
        },
        "calories": {"type": "number"},
        "protein_g": {"type": "number"},
        "carbs_g": {"type": "number"},
        "fat_g": {"type": "number"},
    },
    "required": ["items", "calories", "protein_g", "carbs_g", "fat_g"],
}

SYSTEM = """You estimate calories and macros for one meal description.
Return JSON only.
If the text is not food the person ate (a question, banter, or "why are you yelling at me"), return items: [] and zeros.
If they state calories or grams, copy those numbers exactly onto that food.
Each item's calories are the total for the amount they ate, not per 100 g.
The top-level calories, protein_g, carbs_g, and fat_g are the sum of the items.
Do not invent a packaged product that does not match their words.
"""


def call_openai(api_key, system, user):
    body = {
        "model": MODEL,
        "temperature": 0,
        "messages": [
            {"role": "system", "content": system},
            {"role": "user", "content": user},
        ],
        "response_format": {
            "type": "json_schema",
            "json_schema": {
                "name": "meal_estimate",
                "strict": True,
                "schema": SCHEMA,
            },
        },
    }
    request = urllib.request.Request(
        "https://api.openai.com/v1/chat/completions",
        data=json.dumps(body).encode(),
        headers={
            "Authorization": f"Bearer {api_key}",
            "Content-Type": "application/json",
        },
    )
    with urllib.request.urlopen(request, timeout=120) as response:
        payload = json.loads(response.read().decode())
    content = payload["choices"][0]["message"]["content"]
    return json.loads(content)


def hint_block():
    hints = json.loads(HINTS.read_text())
    lines = []
    for row in hints["rows"]:
        unit = row.get("reference_unit") or ""
        qty = row.get("reference_quantity")
        lines.append(
            f"- {row.get('name')} ({', '.join(row.get('aliases') or [])}): "
            f"{row.get('calories')} kcal, {row.get('protein_g')} g protein, "
            f"{row.get('carbs_g')} g carbs, {row.get('fat_g')} g fat per {qty} {unit}."
        )
    return (
        "Use these bundled reference rows when the food and the portion match. "
        "They are densities or label servings, not a license to ignore the amount they ate. "
        "If nothing matches, estimate the plate yourself.\n" + "\n".join(lines)
    )


def run_arm(api_key, arm, system, fixtures):
    results = []
    for fixture in fixtures:
        estimate = call_openai(api_key, system, fixture["utterance"])
        items = estimate.get("items") or []
        results.append(
            {
                "id": fixture["id"],
                "utterance": fixture["utterance"],
                "committed": bool(items),
                "kcal": estimate.get("calories") or 0,
                "protein_g": estimate.get("protein_g") or 0,
                "carbs_g": estimate.get("carbs_g") or 0,
                "fat_g": estimate.get("fat_g") or 0,
                "items": items,
            }
        )
        print(f"arm {arm} #{fixture['id']}: {estimate.get('calories')} kcal", flush=True)
    return {"arm": arm, "model": MODEL, "temperature": 0, "results": results}


def main():
    api_key = os.environ.get("OPENAI_API_KEY", "").strip()
    if not api_key:
        sys.exit("OPENAI_API_KEY is not set. See docs/logging-eval.md. Do not commit a key.")
    fixtures = json.loads(FIXTURES.read_text())["fixtures"]
    OUT.mkdir(parents=True, exist_ok=True)
    arms = [("B", SYSTEM)]
    if "--b-only" not in sys.argv:
        arms.append(("C", SYSTEM + "\n\n" + hint_block()))
    if "--c-only" in sys.argv:
        arms = [("C", SYSTEM + "\n\n" + hint_block())]
    for arm, system in arms:
        payload = run_arm(api_key, arm, system, fixtures)
        path = OUT / f"arm-{arm.lower()}.json"
        path.write_text(json.dumps(payload, indent=2))
        print(f"EVAL_RESULT_JSON={path}")


if __name__ == "__main__":
    main()
