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
}

const UNAVAILABLE = "Analiz şu anda tamamlanamadı. Lütfen biraz sonra tekrar deneyin.";

export class ClaudeAnalyzer implements Analyzer {
  constructor(
    private readonly model: string,
    private readonly client = new Anthropic({ timeout: 90_000, maxRetries: 1 }),
    private readonly onUsage?: (usage: Anthropic.Beta.BetaUsage) => void,
  ) {}

  private async run<T extends z.ZodType>(
    schema: T,
    system: string,
    content: Anthropic.Beta.BetaContentBlockParam[],
  ): Promise<z.infer<T>> {
    let response;
    try {
      response = await this.client.beta.messages.create({
        model: this.model,
        max_tokens: 16000,
        betas: ["server-side-fallback-2026-07-01"],
        fallbacks: "default",
        system,
        output_config: { effort: "medium", format: betaZodOutputFormat(schema) },
        messages: [{ role: "user", content }],
      });
    } catch (error) {
      if (error instanceof Anthropic.RateLimitError) {
        throw new ApiError(503, "busy", "Sunucu yoğun. Birkaç dakika sonra tekrar deneyin.");
      }
      // Log the type and status only: request bodies contain photos.
      const status = error instanceof Anthropic.APIError ? error.status : undefined;
      console.error("analysis failed", error instanceof Error ? error.constructor.name : "unknown", status ?? "");
      throw new ApiError(502, "analysis_failed", UNAVAILABLE);
    }
    this.onUsage?.(response.usage);
    if (response.stop_reason === "refusal") {
      throw new ApiError(422, "declined", "Bu fotoğraf analiz edilemiyor. Farklı bir fotoğraf deneyin.");
    }
    if (response.stop_reason !== "end_turn") {
      console.error("analysis stopped early", response.stop_reason);
      throw new ApiError(502, "analysis_failed", UNAVAILABLE);
    }
    const text = response.content.map((block) => (block.type === "text" ? block.text : "")).join("");
    const parsed = schema.safeParse(parseJson(text));
    if (!parsed.success) {
      console.error("analysis did not match the schema");
      throw new ApiError(502, "analysis_failed", UNAVAILABLE);
    }
    return parsed.data;
  }

  private image(data: string, text: string): Anthropic.Beta.BetaContentBlockParam[] {
    return [
      { type: "image", source: { type: "base64", media_type: "image/jpeg", data } },
      { type: "text", text },
    ];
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
