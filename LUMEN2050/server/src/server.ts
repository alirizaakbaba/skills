import { createHash, createHmac, randomBytes, timingSafeEqual } from "node:crypto";
import { createServer, type IncomingMessage, type ServerResponse } from "node:http";
import type { z } from "zod";
import type { Analyzer } from "./analyzer.js";
import { verifyAssertion, verifyAttestation, type AppIdentity } from "./appattest.js";
import { ApiError } from "./errors.js";
import { lookUpProduct } from "./products.js";
import * as s from "./schemas.js";
import type { Store } from "./store.js";

export interface ServerOptions {
  analyzer: Analyzer;
  store: Store;
  challengeSecret: Buffer;
  dailyLimit: number;
  /** Real devices. */
  identity?: AppIdentity;
  /** Simulator only; never set in production. */
  developmentToken?: string;
}

const MAX_BODY = 6 * 1024 * 1024;
const CHALLENGE_TTL_MS = 5 * 60_000;

export function issueChallenge(secret: Buffer, now = Date.now()): string {
  const payload = `${now + CHALLENGE_TTL_MS}.${randomBytes(16).toString("base64url")}`;
  return `${payload}.${createHmac("sha256", secret).update(payload).digest("base64url")}`;
}

export function isValidChallenge(secret: Buffer, challenge: string, now = Date.now()): boolean {
  const [expiry, nonce, mac, ...rest] = challenge.split(".");
  if (!expiry || !nonce || !mac || rest.length) return false;
  const expected = createHmac("sha256", secret).update(`${expiry}.${nonce}`).digest("base64url");
  return safeEqual(mac, expected) && Number(expiry) > now;
}

function safeEqual(a: string, b: string): boolean {
  const x = createHash("sha256").update(a).digest();
  const y = createHash("sha256").update(b).digest();
  return timingSafeEqual(x, y);
}

async function readBody(req: IncomingMessage): Promise<Buffer> {
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of req) {
    size += (chunk as Buffer).length;
    if (size > MAX_BODY) throw new ApiError(413, "too_large", "Fotoğraf çok büyük.");
    chunks.push(chunk as Buffer);
  }
  return Buffer.concat(chunks);
}

function parse<T extends z.ZodType>(schema: T, body: Buffer): z.infer<T> {
  let json: unknown;
  try {
    json = JSON.parse(body.toString("utf8"));
  } catch {
    throw new ApiError(400, "bad_request", "Geçersiz istek.");
  }
  const result = schema.safeParse(json);
  if (!result.success) throw new ApiError(400, "bad_request", "Geçersiz istek.");
  return result.data;
}

const unauthorized = () => new ApiError(401, "unauthorized", "Cihaz doğrulanamadı.");

export function createApp(options: ServerOptions) {
  const { analyzer, store } = options;

  /** Returns the caller's identity for rate limiting. */
  async function authenticate(req: IncomingMessage, path: string, body: Buffer): Promise<string> {
    const token = req.headers["x-lumen-dev-token"];
    if (options.developmentToken && typeof token === "string") {
      if (safeEqual(token, options.developmentToken)) return "development";
      throw unauthorized();
    }
    const keyId = req.headers["x-lumen-key-id"];
    const assertion = req.headers["x-lumen-assertion"];
    if (!options.identity || typeof keyId !== "string" || typeof assertion !== "string") throw unauthorized();
    const key = await store.getKey(keyId);
    if (!key) throw new ApiError(401, "unknown_device", "Cihaz doğrulanamadı.");
    let counter: number;
    try {
      const clientData = Buffer.concat([Buffer.from(`${path}\n`), body]);
      counter = verifyAssertion(
        options.identity, key.publicKey, key.counter, Buffer.from(assertion, "base64"), clientData);
    } catch {
      throw unauthorized();
    }
    if (!(await store.advanceCounter(keyId, counter))) throw unauthorized();
    return keyId;
  }

  async function attest(body: Buffer) {
    let request: { keyId?: unknown; attestation?: unknown; challenge?: unknown };
    try {
      request = JSON.parse(body.toString("utf8"));
    } catch {
      throw new ApiError(400, "bad_request", "Geçersiz istek.");
    }
    const { keyId, attestation, challenge } = request ?? {};
    if (
      !options.identity ||
      typeof keyId !== "string" ||
      typeof attestation !== "string" ||
      typeof challenge !== "string" ||
      !isValidChallenge(options.challengeSecret, challenge)
    ) {
      throw unauthorized();
    }
    let publicKey: string;
    try {
      publicKey = verifyAttestation(
        options.identity, Buffer.from(keyId, "base64"), Buffer.from(attestation, "base64"), challenge);
    } catch (error) {
      console.error(error instanceof Error ? error.message : "attestation failed");
      throw unauthorized();
    }
    await store.addKey(keyId, publicKey);
    return {};
  }

  const analyses: Record<string, (body: Buffer) => () => Promise<unknown>> = {
    "/v1/analyze/face": (b) => { const r = parse(s.ImageRequest, b); return () => analyzer.face(r); },
    "/v1/analyze/body": (b) => { const r = parse(s.BodyRequest, b); return () => analyzer.body(r); },
    "/v1/analyze/food": (b) => { const r = parse(s.ImageRequest, b); return () => analyzer.food(r); },
    "/v1/analyze/product": (b) => { const r = parse(s.ImageRequest, b); return () => lookUpProduct(analyzer, store, r); },
    "/v1/program": (b) => { const r = parse(s.ProgramRequest, b); return () => analyzer.program(r); },
  };

  async function route(req: IncomingMessage): Promise<unknown> {
    const path = new URL(req.url ?? "/", "http://localhost").pathname;
    if (req.method === "GET" && path === "/health") return { ok: true };
    if (req.method === "GET" && path === "/v1/challenge") {
      return { challenge: issueChallenge(options.challengeSecret) };
    }
    if (req.method === "POST" && path === "/v1/attest") return attest(await readBody(req));
    if (req.method === "POST" && path === "/v1/products/confirm") {
      const body = await readBody(req);
      await authenticate(req, path, body);
      const { productId } = parse(s.ConfirmRequest, body);
      if (!(await store.confirmProduct(productId))) {
        throw new ApiError(404, "not_found", "Ürün kaydedilemedi. Tekrar tarayın.");
      }
      return {};
    }
    const prepare = Object.hasOwn(analyses, path) ? analyses[path] : undefined;
    if (req.method === "POST" && prepare) {
      const body = await readBody(req);
      const subject = await authenticate(req, path, body);
      const run = prepare(body);
      if (!(await store.consumeQuota(subject, options.dailyLimit))) {
        throw new ApiError(429, "daily_limit", "Bugünkü analiz hakkınız doldu. Yarın tekrar deneyin.");
      }
      return run();
    }
    throw new ApiError(404, "not_found", "Bulunamadı.");
  }

  function send(res: ServerResponse, status: number, value: unknown) {
    res.writeHead(status, {
      "content-type": "application/json; charset=utf-8",
      "cache-control": "no-store",
      "x-content-type-options": "nosniff",
    });
    res.end(JSON.stringify(value));
  }

  const server = createServer((req, res) => {
    route(req).then(
      (value) => send(res, 200, value),
      (error: unknown) => {
        const known = error instanceof ApiError;
        if (!known) console.error("request failed", error instanceof Error ? error.message : "unknown");
        send(res, known ? error.status : 500, {
          error: {
            code: known ? error.code : "internal",
            message: known ? error.message : "Beklenmeyen bir sorun oluştu.",
          },
        });
      },
    );
  });
  server.requestTimeout = 120_000;
  return server;
}
