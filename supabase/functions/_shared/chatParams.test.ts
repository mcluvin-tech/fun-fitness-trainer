import assert from "node:assert/strict";
import test from "node:test";
import {
  OPENAI_CHAT_MODEL,
  chatRequestBody,
  completionTokenField,
  modelAllowsCustomTemperature,
  modelSupportsReasoningEffort,
} from "./chatParams.ts";

const messages = [{ role: "user", content: "pad thai" }];

test("gpt-6-luna omits temperature and uses completion tokens plus reasoning none", () => {
  assert.equal(OPENAI_CHAT_MODEL, "gpt-6-luna");
  assert.equal(modelSupportsReasoningEffort("gpt-6-luna"), true);
  assert.equal(modelAllowsCustomTemperature("gpt-6-luna"), false);
  assert.equal(completionTokenField("gpt-6-luna"), "max_completion_tokens");

  const body = chatRequestBody(messages, {
    model: "gpt-6-luna",
    temperature: 0,
    maxTokens: 800,
    json: true,
  });
  assert.equal(body.model, "gpt-6-luna");
  assert.equal(body.temperature, undefined);
  assert.equal(body.max_tokens, undefined);
  assert.equal(body.max_completion_tokens, 800);
  assert.equal(body.reasoning_effort, "none");
  assert.deepEqual(body.response_format, { type: "json_object" });
});

test("a 4o-family model keeps temperature and max_tokens and skips reasoning", () => {
  for (const model of ["gpt-4o", "gpt-4o-mini"]) {
    assert.equal(modelSupportsReasoningEffort(model), false);
    assert.equal(modelAllowsCustomTemperature(model), true);
    const body = chatRequestBody(messages, {
      model,
      temperature: 0,
      maxTokens: 800,
    });
    assert.equal(body.temperature, 0);
    assert.equal(body.max_tokens, 800);
    assert.equal(body.max_completion_tokens, undefined);
    assert.equal(body.reasoning_effort, undefined);
  }
});

test("strict JSON schema is passed through unchanged", () => {
  const schema = { type: "json_schema", json_schema: { name: "meal_estimate", strict: true } };
  const body = chatRequestBody(messages, {
    responseFormat: schema,
    temperature: 0.8,
  });
  assert.equal(body.model, "gpt-6-luna");
  assert.equal(body.temperature, undefined);
  assert.equal(body.reasoning_effort, "none");
  assert.equal(body.response_format, schema);
});
