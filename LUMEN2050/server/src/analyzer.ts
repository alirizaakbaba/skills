import Anthropic from "@anthropic-ai/sdk";
import { betaZodOutputFormat } from "@anthropic-ai/sdk/helpers/beta/zod";
import type { z } from "zod";
import { ApiError } from "./errors.js";
import * as prompts from "./prompts.js";
import * as s from "./schemas.js";

export interface Analyzer {
  face(req: z.infer<typeof s.ImageRequest>): Promise<z.infer<typeof s.FaceResult>>;
  body(req: z.infer<typeof s.BodyRequest>): Promise<z.infer<typeof s.BodyResult>>;
  food(req: z.infer<typeof s.ImageRequest>): Promise<z.infer<typeof s.FoodResult>>;
  program(req: z.infer<typeof s.ProgramRequest>): Promise<z.infer<typeof s.ProgramResult>>;
  identifyProduct(req: z.infer<typeof s.ImageRequest>): Promise<z.infer<typeof s.ProductIdentity>>;
  searchProduct(brand: string, name: string): Promise<z.infer<typeof s.ProductSearch>>;
}

const UNAVAILABLE = "Analiz şu anda tamamlanamadı. Lütfen biraz sonra tekrar deneyin.";

/** Content blocks behind each parsed result, so search sources can be checked. */
const lastResults = new WeakMap<object, Anthropic.Beta.BetaContentBlock[]>();

export class ClaudeAnalyzer implements Analyzer {
  constructor(
    private readonly model: string,
    private readonly client = new Anthropic({ timeout: 90_000, maxRetries: 1 }),
    private readonly onUsage?: (usage: Anthropic.Beta.BetaUsage) => void,
    private readonly productModel = "claude-haiku-5-5",
  ) {}

  private async run<T extends z.ZodType>(
    schema: T,
    system: string,
    content: Anthropic.Beta.BetaContentBlockParam[],
    options: { model?: string; tools?: Anthropic.Beta.BetaToolUnion[] } = {},
  ): Promise<z.infer<T>> {
    const model = options.model ?? this.model;
    const messages: Anthropic.Beta.BetaMessageParam[] = [{ role: "user", content }];
    const results: Anthropic.Beta.BetaContentBlock[] = [];
    let response;
    try {
      // A long search can pause; send it back unchanged to let it finish.
      for (let turn = 0; ; turn++) {
        response = await this.client.beta.messages.create({
          model,
          max_tokens: 16000,
          // Haiku has no server-side refusal fallback.
          ...(model.includes("haiku")
            ? {}
            : { betas: ["server-side-fallback-2026-07-01"], fallbacks: "default" as const }),
          system,
          tools: options.tools,
          output_config: { effort: "medium", format: betaZodOutputFormat(schema) },
          messages,
        });
        this.onUsage?.(response.usage);
        results.push(...response.content);
        if (response.stop_reason !== "pause_turn" || turn >= 2) break;
        messages.push({ role: "assistant", content: response.content });
      }
    } catch (error) {
      if (error instanceof Anthropic.RateLimitError) {
        throw new ApiError(503, "busy", "Sunucu yoğun. Birkaç dakika sonra tekrar deneyin.");
      }
      // Log the type and status only: request bodies contain photos.
      const status = error instanceof Anthropic.APIError ? error.status : undefined;
      console.error("analysis failed", error instanceof Error ? error.constructor.name : "unknown", status ?? "");
      throw new ApiError(502, "analysis_failed", UNAVAILABLE);
    }
    if (response.stop_reason === "refusal") {
      throw new ApiError(422, "declined", "Bu fotoğraf analiz edilemiyor. Farklı bir fotoğraf deneyin.");
    }
    if (response.stop_reason !== "end_turn") {
      console.error("analysis stopped early", response.stop_reason);
      throw new ApiError(502, "analysis_failed", UNAVAILABLE);
    }
    const text = response.content.findLast((block) => block.type === "text")?.text ?? "";
    const parsed = schema.safeParse(parseJson(text));
    if (!parsed.success) {
      console.error("analysis did not match the schema");
      throw new ApiError(502, "analysis_failed", UNAVAILABLE);
    }
    lastResults.set(parsed.data as object, results);
    return parsed.data;
  }

  private image(data: string, text: string): Anthropic.Beta.BetaContentBlockParam[] {
    return [
      { type: "image", source: { type: "base64", media_type: "image/jpeg", data } },
      { type: "text", text },
    ];
  }

  identifyProduct(req: z.infer<typeof s.ImageRequest>) {
    return this.run(s.ProductIdentity, prompts.PRODUCT_PROMPT, this.image(req.image, "Which product is this?"), {
      model: this.productModel,
    });
  }

  async searchProduct(brand: string, name: string) {
    const found = await this.run(
      s.ProductSearch,
      prompts.SEARCH_PROMPT,
      [{ type: "text", text: `Brand: ${brand}\nProduct: ${name}` }],
      {
        model: this.productModel,
        tools: [{ type: "web_search_20260318", name: "web_search", max_uses: 2, allowed_callers: ["direct"] }],
      },
    );
    // Trust only an address the search actually returned; anything else is treated as not found.
    const urls = (lastResults.get(found) ?? []).flatMap((block) =>
      block.type === "web_search_tool_result" && Array.isArray(block.content) ? block.content.map((r) => r.url) : [],
    );
    return urls.includes(found.sourceUrl) ? found : { ...found, found: false };
  }

  async face(req: z.infer<typeof s.ImageRequest>) {
    const result = await this.run(s.FaceResult, prompts.FACE_PROMPT, this.image(req.image, "Review this face photo."));
    if (result.usable && !hasEveryRegion(result.regions.map((r) => r.region))) {
      throw new ApiError(502, "analysis_failed", UNAVAILABLE);
    }
    return result;
  }

  async body(req: z.infer<typeof s.BodyRequest>) {
    const result = await this.run(s.BodyResult, prompts.BODY_PROMPT, this.image(req.image, prompts.bodyContext(req)));
    if (result.usable && result.bodyFatLow > result.bodyFatHigh) {
      throw new ApiError(502, "analysis_failed", UNAVAILABLE);
    }
    return result;
  }

  food(req: z.infer<typeof s.ImageRequest>) {
    return this.run(s.FoodResult, prompts.FOOD_PROMPT, this.image(req.image, "What is in this meal?"));
  }

  async program(req: z.infer<typeof s.ProgramRequest>) {
    const result = await this.run(s.ProgramResult, prompts.PROGRAM_PROMPT, [
      { type: "text", text: prompts.programContext(req) },
    ]);
    if (result.days.length !== req.daysPerWeek) {
      throw new ApiError(502, "analysis_failed", UNAVAILABLE);
    }
    return result;
  }
}

function parseJson(text: string): unknown {
  try {
    return JSON.parse(text);
  } catch {
    return undefined;
  }
}

export function hasEveryRegion(regions: string[]): boolean {
  return regions.length === s.FACE_REGIONS.length && s.FACE_REGIONS.every((r) => regions.includes(r));
}
