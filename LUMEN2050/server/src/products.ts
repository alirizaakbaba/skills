// Packaged products: read the front of the pack, then take the values from the label,
// the shared catalogue, or a web search, in that order.
import { createHash } from "node:crypto";
import type { z } from "zod";
import type { Analyzer } from "./analyzer.js";
import type * as s from "./schemas.js";
import type { Store } from "./store.js";

export interface Nutrition {
  kcalPer100g: number;
  proteinPer100g: number;
  carbsPer100g: number;
  fatPer100g: number;
}

export interface Product extends Nutrition {
  brand: string;
  name: string;
  /** 0 when unknown. */
  packageGrams: number;
  source: "label" | "web" | "catalog";
  /** Page the values came from; empty unless they were found on the web. */
  sourceUrl: string;
}

export interface ProductResponse extends Product {
  usable: boolean;
  rejectionReason: string;
  /** Sent back to confirm the values. Empty when there is nothing new to save. */
  productId: string;
}

export function productKey(brand: string, name: string): string {
  const clean = (text: string) => text.toLocaleLowerCase("tr-TR").replace(/[^\p{L}\p{N}%]+/gu, " ").trim();
  return `${clean(brand)}|${clean(name)}`;
}

/** Rejects numbers that cannot describe 100 g of food. */
export function isPlausible(n: Nutrition): boolean {
  return n.kcalPer100g > 0 && n.proteinPer100g + n.carbsPer100g + n.fatPer100g <= 105;
}

const unusable = (rejectionReason: string): ProductResponse => ({
  usable: false, rejectionReason, productId: "", brand: "", name: "", packageGrams: 0,
  kcalPer100g: 0, proteinPer100g: 0, carbsPer100g: 0, fatPer100g: 0, source: "web", sourceUrl: "",
});

export async function lookUpProduct(
  analyzer: Analyzer,
  store: Store,
  request: z.infer<typeof s.ImageRequest>,
): Promise<ProductResponse> {
  const seen = await analyzer.identifyProduct(request);
  if (!seen.usable) return unusable(seen.rejectionReason);
  const key = productKey(seen.brand, seen.name);
  if (key.startsWith("|") || key.endsWith("|")) {
    return unusable("Markayı ve ürün adını okuyamadım. Paketin önünü yakından çek.");
  }

  let product: Product | undefined;
  const label: Product = {
    brand: seen.brand, name: seen.name, packageGrams: seen.packageGrams,
    kcalPer100g: seen.kcalPer100g, proteinPer100g: seen.proteinPer100g,
    carbsPer100g: seen.carbsPer100g, fatPer100g: seen.fatPer100g,
    source: "label", sourceUrl: "",
  };
  if (seen.labelVisible && isPlausible(label)) {
    product = label;
  } else {
    const saved = await store.getProduct(key);
    if (saved) {
      return { ...saved, source: "catalog", usable: true, rejectionReason: "", productId: "" };
    }
    const found = await analyzer.searchProduct(seen.brand, seen.name);
    if (found.found && isPlausible(found)) {
      product = {
        brand: seen.brand, name: seen.name, packageGrams: seen.packageGrams,
        kcalPer100g: found.kcalPer100g, proteinPer100g: found.proteinPer100g,
        carbsPer100g: found.carbsPer100g, fatPer100g: found.fatPer100g,
        source: "web", sourceUrl: found.sourceUrl,
      };
    }
  }
  if (!product) return unusable("Bu ürünün değerlerini bulamadım. Arkasındaki besin tablosunu çek.");

  // Only values the server produced can be confirmed, so no client can write its own into the catalogue.
  const productId = createHash("sha256").update(JSON.stringify(product)).digest("hex");
  await store.putPendingProduct(productId, product);
  return { ...product, usable: true, rejectionReason: "", productId };
}
