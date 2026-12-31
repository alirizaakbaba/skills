import { z } from "zod";

// Mirrored by LumenCore/Sources/LumenCore/APIModels.swift. Change both together.

export const FACE_REGIONS = ["forehead", "eyes", "cheeks", "nose", "lips", "jaw"] as const;
export const BODY_AREAS = ["chest", "back", "shoulders", "arms", "core", "glutes", "legs"] as const;
const CONFIDENCE = z.enum(["low", "medium", "high"]);
const score = z.number().int().min(0).max(100);
const macro = z.number().min(0).max(100);

export const FaceResult = z.object({
  usable: z.boolean(),
  rejectionReason: z.string(),
  regions: z.array(
    z.object({
      region: z.enum(FACE_REGIONS),
      score,
      observation: z.string(),
      advice: z.array(z.string()),
    }),
  ),
  summary: z.string(),
});

export const BodyResult = z.object({
  usable: z.boolean(),
  rejectionReason: z.string(),
  bodyFatLow: z.number().min(0).max(70),
  bodyFatHigh: z.number().min(0).max(70),
  confidence: CONFIDENCE,
  proportionNotes: z.string(),
  focusAreas: z.array(z.object({ area: z.enum(BODY_AREAS), reason: z.string() })),
  summary: z.string(),
});

export const FoodResult = z.object({
  usable: z.boolean(),
  rejectionReason: z.string(),
  items: z.array(
    z.object({
      name: z.string(),
      grams: z.number().min(1).max(3000),
      kcalPer100g: z.number().min(0).max(900),
      proteinPer100g: macro,
      carbsPer100g: macro,
      fatPer100g: macro,
      confidence: CONFIDENCE,
    }),
  ),
  note: z.string(),
});

const nutrition = {
  kcalPer100g: z.number().min(0).max(900),
  proteinPer100g: macro,
  carbsPer100g: macro,
  fatPer100g: macro,
};

export const ProductIdentity = z.object({
  usable: z.boolean(),
  rejectionReason: z.string(),
  brand: z.string(),
  name: z.string(),
  packageGrams: z.number().min(0).max(10000),
  labelVisible: z.boolean(),
  ...nutrition,
});

export const ProductSearch = z.object({
  found: z.boolean(),
  sourceUrl: z.string(),
  ...nutrition,
});

export const ProgramResult = z.object({
  days: z.array(
    z.object({
      title: z.string(),
      exercises: z.array(
        z.object({
          name: z.string(),
          sets: z.number().int().min(1).max(10),
          reps: z.string(),
          restSeconds: z.number().int().min(0).max(600),
          tip: z.string(),
        }),
      ),
    }),
  ),
  note: z.string(),
});

// ---- Requests ----

const MAX_IMAGE_BYTES = 4 * 1024 * 1024;

const jpeg = z
  .string()
  .max(Math.ceil(MAX_IMAGE_BYTES / 3) * 4)
  .regex(/^[A-Za-z0-9+/]+={0,2}$/)
  .refine((b64) => {
    const head = Buffer.from(b64.slice(0, 4), "base64");
    return head[0] === 0xff && head[1] === 0xd8 && head[2] === 0xff;
  }, "not a JPEG");

const sex = z.enum(["female", "male"]);
const adultAge = z.number().int().min(18).max(100);
const heightCm = z.number().min(120).max(230);
const weightKg = z.number().min(35).max(300);

export const ImageRequest = z.strictObject({ image: jpeg });

export const ConfirmRequest = z.strictObject({ productId: z.string().regex(/^[0-9a-f]{64}$/) });

export const BodyRequest = z.strictObject({
  image: jpeg,
  sex,
  age: adultAge,
  heightCm,
  weightKg,
});

export const ProgramRequest = z.strictObject({
  goal: z.enum(["loseFat", "maintain", "buildMuscle"]),
  daysPerWeek: z.number().int().min(2).max(6),
  equipment: z.enum(["gym", "dumbbells", "bodyweight"]),
  sex,
  age: adultAge,
  heightCm,
  weightKg,
  focusAreas: z.array(z.enum(BODY_AREAS)).max(BODY_AREAS.length),
});
