import { Redis } from "ioredis";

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
}

const today = () => new Date().toISOString().slice(0, 10);

export class MemoryStore implements Store {
  private keys = new Map<string, DeviceKey>();
  private usage = new Map<string, number>();
  private usageDay = today();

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
