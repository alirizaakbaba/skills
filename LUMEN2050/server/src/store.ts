import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname } from "node:path";
import { Redis } from "ioredis";
import { productKey, type Product } from "./products.js";

export interface DeviceKey {
  publicKey: string;
  counter: number;
}

/** State shared between server instances. Use Redis when running more than one. */
export interface Store {
  getKey(keyId: string): Promise<DeviceKey | undefined>;
  addKey(keyId: string, publicKey: string): Promise<void>;
  /** Atomically moves the counter forward; false if it would not increase. */
  advanceCounter(keyId: string, counter: number): Promise<boolean>;
  /** Counts one analysis; false once the daily limit is used up. */
  consumeQuota(subject: string, limit: number): Promise<boolean>;
  /** A confirmed product from the shared catalogue. */
  getProduct(key: string): Promise<Product | undefined>;
  /** Holds a looked-up product until somebody confirms it. */
  putPendingProduct(id: string, product: Product): Promise<void>;
  /** Saves it to the catalogue; false if the id is unknown or has expired. */
  confirmProduct(id: string): Promise<boolean>;
}

/** Values read from a label beat values found on the web. */
const replaces = (next: Product, current?: Product) => !current || (current.source !== "label" && next.source === "label");

const today = () => new Date().toISOString().slice(0, 10);

export class MemoryStore implements Store {
  private keys = new Map<string, DeviceKey>();
  private usage = new Map<string, number>();
  private usageDay = today();
  private products = new Map<string, Product>();
  private pending = new Map<string, Product>();

  /** Without Redis, confirmed products are kept in `productsFile` so they survive a restart. */
  constructor(private readonly productsFile?: string) {
    if (!productsFile) return;
    try {
      this.products = new Map(Object.entries(JSON.parse(readFileSync(productsFile, "utf8")) as Record<string, Product>));
    } catch (error) {
      if ((error as NodeJS.ErrnoException).code !== "ENOENT") throw error;
    }
  }

  async getProduct(key: string) {
    return this.products.get(key);
  }
  async putPendingProduct(id: string, product: Product) {
    this.pending.set(id, product);
    // Keep the waiting list small; the oldest unconfirmed entry goes first.
    if (this.pending.size > 1000) this.pending.delete(this.pending.keys().next().value!);
  }
  async confirmProduct(id: string) {
    const product = this.pending.get(id);
    if (!product) return false;
    const key = productKey(product.brand, product.name);
    if (replaces(product, this.products.get(key))) {
      this.products.set(key, product);
      if (this.productsFile) {
        mkdirSync(dirname(this.productsFile), { recursive: true });
        writeFileSync(this.productsFile, JSON.stringify(Object.fromEntries(this.products), null, 2));
      }
    }
    return true;
  }

  async getKey(keyId: string) {
    const key = this.keys.get(keyId);
    return key && { ...key };
  }
  async addKey(keyId: string, publicKey: string) {
    if (!this.keys.has(keyId)) this.keys.set(keyId, { publicKey, counter: 0 });
  }
  async advanceCounter(keyId: string, counter: number) {
    const key = this.keys.get(keyId);
    if (!key || counter <= key.counter) return false;
    key.counter = counter;
    return true;
  }
  async consumeQuota(subject: string, limit: number) {
    if (this.usageDay !== today()) {
      this.usage.clear();
      this.usageDay = today();
    }
    const used = this.usage.get(subject) ?? 0;
    if (used >= limit) return false;
    this.usage.set(subject, used + 1);
    return true;
  }
}

const ADVANCE = `
local current = redis.call('HGET', KEYS[1], 'counter')
if not current or tonumber(ARGV[1]) <= tonumber(current) then return 0 end
redis.call('HSET', KEYS[1], 'counter', ARGV[1])
return 1`;

export class RedisStore implements Store {
  private redis: Redis;
  constructor(url: string) {
    this.redis = new Redis(url);
  }
  async getProduct(key: string) {
    const value = await this.redis.hget("products", key);
    return value ? (JSON.parse(value) as Product) : undefined;
  }
  async putPendingProduct(id: string, product: Product) {
    await this.redis.set(`pending:${id}`, JSON.stringify(product), "EX", 86_400);
  }
  async confirmProduct(id: string) {
    const value = await this.redis.get(`pending:${id}`);
    if (!value) return false;
    const product = JSON.parse(value) as Product;
    const key = productKey(product.brand, product.name);
    if (replaces(product, await this.getProduct(key))) await this.redis.hset("products", key, value);
    return true;
  }
  async getKey(keyId: string) {
    const value = await this.redis.hgetall(`device:${keyId}`);
    return value.publicKey ? { publicKey: value.publicKey, counter: Number(value.counter) } : undefined;
  }
  async addKey(keyId: string, publicKey: string) {
    const name = `device:${keyId}`;
    await this.redis.multi().hsetnx(name, "publicKey", publicKey).hsetnx(name, "counter", 0).exec();
  }
  async advanceCounter(keyId: string, counter: number) {
    return (await this.redis.eval(ADVANCE, 1, `device:${keyId}`, counter)) === 1;
  }
  async consumeQuota(subject: string, limit: number) {
    const name = `quota:${today()}:${subject}`;
    const used = await this.redis.incr(name);
    if (used === 1) await this.redis.expire(name, 172_800);
    return used <= limit;
  }
}
