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
let reply: { stop_reason: string; text: string; before?: unknown[] };
const queue: (typeof reply)[] = [];
let calls = 0;
let lastRequest: any;
let lastBeta: string | undefined;
const fakeApi = createServer((req, res) => {
  let body = "";
  req.on("data", (c) => (body += c));
  req.on("end", () => {
    lastRequest = JSON.parse(body);
    lastBeta = req.headers["anthropic-beta"] as string;
    calls++;
    reply = queue.shift() ?? reply;
    res.writeHead(200, { "content-type": "application/json" });
    res.end(JSON.stringify({
      id: "msg_test", type: "message", role: "assistant", model: lastRequest.model,
      content: [...(reply.before ?? []), { type: "text", text: reply.text }], stop_reason: reply.stop_reason, stop_sequence: null,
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

test("looks a product up on the web once, then serves it from the saved catalogue", async () => {
  const store = new MemoryStore();
  const fakeUrl = `http://127.0.0.1:${(fakeApi.address() as AddressInfo).port}`;
  const client = new Anthropic({ apiKey: "test", baseURL: fakeUrl, maxRetries: 0 });
  const server = createApp({
    analyzer: new ClaudeAnalyzer("claude-opus-5-6", client),
    store, challengeSecret: Buffer.from("s"), dailyLimit: 20, developmentToken: "dev-token",
  });
  const url = await listen(server);
  const call = async (path: string, body: unknown) => {
    const res = await fetch(url + path, { method: "POST", headers: { "x-lumen-dev-token": "dev-token" }, body: JSON.stringify(body) });
    return { status: res.status, json: (await res.json()) as any };
  };

  const seen = { usable: true, rejectionReason: "", brand: "Ülker", name: "Çikolatalı Gofret", packageGrams: 36,
    labelVisible: false, kcalPer100g: 0, proteinPer100g: 0, carbsPer100g: 0, fatPer100g: 0 };
  const values = { kcalPer100g: 520, proteinPer100g: 6, carbsPer100g: 60, fatPer100g: 28 };
  const identify = { stop_reason: "end_turn", text: JSON.stringify(seen) };
  const search = (sourceUrl: string) => ({
    stop_reason: "end_turn",
    text: JSON.stringify({ found: true, sourceUrl, ...values }),
    before: [
      { type: "server_tool_use", id: "srvtoolu_1", name: "web_search", input: { query: "q" } },
      { type: "web_search_tool_result", tool_use_id: "srvtoolu_1",
        content: [{ type: "web_search_result", url: "https://example.com/gofret", title: "t", encrypted_content: "x", page_age: null }] },
    ],
  });

  // An address the search never returned is not trusted.
  queue.push(identify, search("https://invented.example.com"));
  assert.equal((await call("/v1/analyze/product", { image })).json.usable, false);

  queue.push(identify, search("https://example.com/gofret"));
  const first = (await call("/v1/analyze/product", { image })).json;
  assert.equal(first.source, "web");
  assert.equal(first.kcalPer100g, 520);
  assert.equal(lastRequest.model, "claude-haiku-5-5");
  assert.equal(lastRequest.tools[0].type, "web_search_20260318");
  assert.equal(lastRequest.fallbacks, undefined);

  assert.equal((await call("/v1/products/confirm", { productId: "0".repeat(64) })).status, 404);
  assert.equal((await call("/v1/products/confirm", { productId: first.productId })).status, 200);

  calls = 0;
  queue.push(identify);
  const second = (await call("/v1/analyze/product", { image })).json;
  assert.equal(second.source, "catalog");
  assert.equal(second.kcalPer100g, 520);
  assert.equal(calls, 1, "no second web search");
  server.close();
});
