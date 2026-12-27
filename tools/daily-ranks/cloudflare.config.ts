import { bindings, defineConfig, triggers } from "cf/config";
import * as entrypoint from "./worker.mjs" with { type: "cf-worker" };

export default defineConfig({
  worker: {
    name: "slashfm-daily-ranks",
    compatibilityDate: "2026-12-27",
    entrypoint,
    workersDev: true,
    previewUrls: false,
    env: {
      DB: bindings.d1({ name: "slashfm-daily-ranks" }),
      READS: bindings.rateLimit({ namespace: "7261041", simple: { limit: 90, period: 60 } }),
      WRITES: bindings.rateLimit({ namespace: "7261042", simple: { limit: 20, period: 60 } }),
    },
    triggers: [triggers.scheduled({ schedule: "17 0 * * *" })],
    observability: {
      enabled: true,
      redactQueryString: true,
      logs: { enabled: true, invocationLogs: false },
      traces: { enabled: true, headSamplingRate: 0.01 },
    },
  },
});
