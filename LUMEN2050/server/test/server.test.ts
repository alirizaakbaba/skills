import assert from "node:assert/strict";
import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { after, before, test } from "node:test";
import Anthropic from "@anthropic-ai/sdk";
import { ClaudeAnalyzer } from "../src/analyzer.js";
import { createApp, isValidChallenge, issueChallenge } from "../src/server.js";
import { MemoryStore } from "../src/store.js";

const listen = (server: ReturnType<typeof createServer>) =>
  new Promise<string>((done) => server.listen(0, () => done(`http://127.0.0.1:${(server.address() as AddressInfo).port}`)));

// Stands in for the Anthropic API so the real SDK request and parsing code runs.
let reply: { stop_reason: string; text: string };
let lastRequest: any;
let lastBeta: string | undefined;
const fakeApi = createServer((req, res) => {
  let body = "";
  req.on("data", (c) => (body += c));
  req.on("end", () => {
    lastRequest = JSON.parse(body);
    lastBeta = req.headers["anthropic-beta"] as string;
    res.writeHead(200, { "content-type": "application/json" });
    res.end(JSON.stringify({
      id: "msg_test", type: "message", role: "assistant", model: lastRequest.model,
      content: [{ type: "text", text: reply.text }], stop_reason: reply.stop_reason, stop_sequence: null,
      usage: { input_tokens: 1, output_tokens: 1 },
    }));
  });
});

let base: string;
let app: ReturnType<typeof createApp>;
const image = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0, 0]).toString("base64");

before(async () => {
  const client = new Anthropic({ apiKey: "test", baseURL: await listen(fakeApi), maxRetries: 0 });
  app = createApp({
    analyzer: new ClaudeAnalyzer("claude-opus-5-6", client),
    store: new MemoryStore(),
    challengeSecret: Buffer.from("secret"),
    dailyLimit: 3,
    developmentToken: "dev-token",
  });
  base = await listen(app);
});
after(() => { app.close(); fakeApi.close(); });

const post = async (path: string, body: unknown, token: string | null = "dev-token") => {
  const res = await fetch(base + path, {
    method: "POST",
    headers: token ? { "x-lumen-dev-token": token } : {},
    body: JSON.stringify(body),
  });
  return { status: res.status, json: (await res.json()) as any };
};

const meal = {
  usable: true, rejectionReason: "", note: "",
  items: [{ name: "Mercimek çorbası", grams: 250, kcalPer100g: 60, proteinPer100g: 3.5, carbsPer100g: 8, fatPer100g: 1.5, confidence: "medium" }],
};

test("rejects callers without credentials and bad input", async () => {
  assert.equal((await post("/v1/analyze/food", { image }, null)).status, 401);
  assert.equal((await post("/v1/analyze/food", { image }, "wrong")).status, 401);
  assert.equal((await post("/v1/analyze/food", { image: "bm90IGEganBlZw==" })).status, 400);
  assert.equal((await post("/v1/analyze/body", { image, sex: "male", age: 16, heightCm: 170, weightKg: 60 })).status, 400);
  assert.equal((await post("/v1/nothing", {})).status, 404);
  assert.equal((await post("/constructor", {})).status, 404);
});

test("returns the model's structured result, handles refusals and enforces the daily limit", async () => {
  reply = { stop_reason: "end_turn", text: JSON.stringify(meal) };
  const ok = await post("/v1/analyze/food", { image });
  assert.equal(ok.status, 200);
  assert.deepEqual(ok.json, meal);
  assert.equal(lastRequest.model, "claude-opus-5-6");
  assert.equal(lastRequest.fallbacks, "default");
  assert.equal(lastRequest.output_config.format.type, "json_schema");
  assert.equal(lastRequest.messages[0].content[0].source.media_type, "image/jpeg");
  assert.match(lastBeta ?? "", /server-side-fallback-2026-07-01/);

  reply = { stop_reason: "refusal", text: "" };
  assert.equal((await post("/v1/analyze/food", { image })).status, 422);
  reply = { stop_reason: "max_tokens", text: "{" };
  assert.equal((await post("/v1/analyze/food", { image })).status, 502);
  assert.equal((await post("/v1/analyze/food", { image })).status, 429);
});

test("challenges expire and cannot be forged", () => {
  const secret = Buffer.from("s");
  const challenge = issueChallenge(secret, 1000);
  assert.ok(isValidChallenge(secret, challenge, 2000));
  assert.ok(!isValidChallenge(secret, challenge, 1000 + 6 * 60_000));
  assert.ok(!isValidChallenge(Buffer.from("other"), challenge, 2000));
});
