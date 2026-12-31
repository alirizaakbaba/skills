// Runs the same photos through several models and reports results, time and real cost.
//
//   npm run compare -- <folder>
//
// <folder>/food/*.jpg            meals
// <folder>/face/*.jpg            faces
// <folder>/body/*.jpg + body/body.json  {"sex":"male","age":30,"heightCm":178,"weightKg":75}
// <folder>/truth.csv (optional)  file;grams;kcal  for weighed meals
//
// Every photo is sent to the Anthropic API and billed. Each scan runs RUNS times (default 2)
// to show how much a model disagrees with itself.
import { existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import Anthropic from "@anthropic-ai/sdk";
import { ClaudeAnalyzer } from "../src/analyzer.js";

// USD per million tokens. https://platform.claude.com/docs/en/about-claude/pricing
const PRICES: Record<string, { input: number; output: number }> = {
  "claude-haiku-5-5": { input: 0.1, output: 0.5 },
  "claude-sonnet-5-6": { input: 2, output: 10 },
};

const root = process.argv[2];
if (!root) throw new Error("usage: npm run compare -- <folder>");
const runs = Number(process.env.RUNS ?? 2);

const truth = new Map<string, number>();
if (existsSync(join(root, "truth.csv"))) {
  for (const line of readFileSync(join(root, "truth.csv"), "utf8").split(/\r?\n/).slice(1)) {
    const [file, , kcal] = line.split(";");
    if (file && Number(kcal) > 0) truth.set(file.trim(), Number(kcal));
  }
}

const photos = (kind: string) =>
  existsSync(join(root, kind)) ? readdirSync(join(root, kind)).filter((f) => /\.jpe?g$/i.test(f)).sort() : [];

interface Row {
  model: string; kind: string; file: string; run: number;
  value: number | null; summary: string; seconds: number; cost: number;
}
const rows: Row[] = [];
const client = new Anthropic({ timeout: 120_000, maxRetries: 2 });

for (const [model, price] of Object.entries(PRICES)) {
  let cost = 0;
  const analyzer = new ClaudeAnalyzer(model, client, (u) => {
    cost += (u.input_tokens * price.input + u.output_tokens * price.output) / 1_000_000;
  });
  for (const kind of ["food", "face", "body"] as const) {
    for (const file of photos(kind)) {
      const image = readFileSync(join(root, kind, file)).toString("base64");
      for (let run = 1; run <= runs; run++) {
        cost = 0;
        const start = Date.now();
        let value: number | null = null;
        let summary: string;
        try {
          if (kind === "food") {
            const r = await analyzer.food({ image });
            value = r.usable ? r.items.reduce((sum, i) => sum + (i.kcalPer100g * i.grams) / 100, 0) : null;
            summary = r.usable ? r.items.map((i) => `${i.name} ${Math.round(i.grams)} g`).join(", ") : r.rejectionReason;
          } else if (kind === "face") {
            const r = await analyzer.face({ image });
            value = r.usable ? r.regions.reduce((sum, x) => sum + x.score, 0) / r.regions.length : null;
            summary = r.usable ? r.regions.map((x) => `${x.region} ${x.score}`).join(", ") : r.rejectionReason;
          } else {
            const person = JSON.parse(readFileSync(join(root, "body", "body.json"), "utf8"));
            const r = await analyzer.body({ image, ...person });
            value = r.usable ? (r.bodyFatLow + r.bodyFatHigh) / 2 : null;
            summary = r.usable ? `%${r.bodyFatLow}-${r.bodyFatHigh}, ${r.confidence}` : r.rejectionReason;
          }
        } catch (error) {
          summary = `HATA: ${error instanceof Error ? error.message : "bilinmiyor"}`;
        }
        rows.push({ model, kind, file, run, value, summary, seconds: (Date.now() - start) / 1000, cost });
        console.log(model, kind, file, run, value?.toFixed(0) ?? "-", `$${cost.toFixed(4)}`);
      }
    }
  }
}

const mean = (xs: number[]) => (xs.length ? xs.reduce((a, b) => a + b, 0) / xs.length : NaN);
const report = ["# Model karşılaştırması", "",
  "| Model | Tarama | Adet | Ortalama maliyet | Ortalama süre | Aynı fotoğrafta fark | Kalori hatası | Başarısız |",
  "|---|---|---|---|---|---|---|---|"];
for (const model of Object.keys(PRICES)) {
  for (const kind of ["food", "face", "body"]) {
    const set = rows.filter((r) => r.model === model && r.kind === kind);
    if (!set.length) continue;
    const spread = [...new Set(set.map((r) => r.file))].flatMap((file) => {
      const values = set.filter((r) => r.file === file && r.value !== null).map((r) => r.value!);
      return values.length > 1 ? [Math.max(...values) - Math.min(...values)] : [];
    });
    const errors = kind === "food"
      ? set.flatMap((r) => (r.value !== null && truth.has(r.file) ? [Math.abs(r.value / truth.get(r.file)! - 1) * 100] : []))
      : [];
    report.push(`| ${model} | ${kind} | ${set.length} | $${mean(set.map((r) => r.cost)).toFixed(4)} | ` +
      `${mean(set.map((r) => r.seconds)).toFixed(1)} sn | ${spread.length ? mean(spread).toFixed(1) : "-"} | ` +
      `${errors.length ? "%" + mean(errors).toFixed(0) : "-"} | ${set.filter((r) => r.value === null).length} |`);
  }
}
report.push("", "## Tek tek sonuçlar", "");
for (const r of rows) report.push(`- ${r.kind}/${r.file} · ${r.model} · ${r.run}: ${r.summary}`);
mkdirSync("compare-results", { recursive: true });
writeFileSync("compare-results/report.md", report.join("\n"));
console.log("\ncompare-results/report.md");
