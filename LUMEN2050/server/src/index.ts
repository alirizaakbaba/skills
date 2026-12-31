import { X509Certificate, randomBytes } from "node:crypto";
import { readFileSync } from "node:fs";
import { ClaudeAnalyzer } from "./analyzer.js";
import type { AppIdentity } from "./appattest.js";
import { createApp } from "./server.js";
import { MemoryStore, RedisStore } from "./store.js";

const env = process.env;
const production = env.NODE_ENV === "production";

function required(name: string): string {
  const value = env[name];
  if (!value) throw new Error(`${name} is required`);
  return value;
}

let identity: AppIdentity | undefined;
if (env.APPLE_APP_ID) {
  identity = {
    appId: env.APPLE_APP_ID,
    rootCertificate: new X509Certificate(readFileSync(required("APPLE_ROOT_CA_PATH"))),
    allowDevelopment: env.APP_ATTEST_ALLOW_DEVELOPMENT === "true",
  };
}

if (production) {
  required("APPLE_APP_ID");
  required("CHALLENGE_SECRET");
  required("REDIS_URL");
  if (env.DEVELOPMENT_TOKEN) throw new Error("DEVELOPMENT_TOKEN must not be set in production");
} else if (!identity && !env.DEVELOPMENT_TOKEN) {
  throw new Error("Set DEVELOPMENT_TOKEN (simulator) or APPLE_APP_ID (device)");
}

const app = createApp({
  analyzer: new ClaudeAnalyzer(
    env.LUMEN_MODEL ?? "claude-opus-5-6",
    undefined,
    undefined,
    env.LUMEN_MODEL_PRODUCT || "claude-haiku-5-5",
  ),
  store: env.REDIS_URL ? new RedisStore(env.REDIS_URL) : new MemoryStore(env.PRODUCTS_FILE || "data/products.json"),
  challengeSecret: env.CHALLENGE_SECRET ? Buffer.from(env.CHALLENGE_SECRET) : randomBytes(32),
  dailyLimit: Number(env.DAILY_LIMIT ?? 40),
  identity,
  developmentToken: env.DEVELOPMENT_TOKEN,
});

const port = Number(env.PORT ?? 8787);
app.listen(port, () => console.log(`LUMEN server listening on :${port}`));
