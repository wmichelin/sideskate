import { bindings, defineConfig } from "cf/config";
import * as entrypoint from "./worker.mjs" with { type: "cf-worker" };

export default defineConfig({
  worker: {
    name: "slashfm-play-stats",
    compatibilityDate: "2026-12-27",
    entrypoint,
    workersDev: true,
    previewUrls: false,
    env: {
      BATCHES: bindings.rateLimit({ namespace: "7261043", simple: { limit: 90, period: 60 } }),
    },
    // Collector URLs contain game keys. Don't trace those subrequests.
    observability: {
      enabled: true,
      redactQueryString: true,
      logs: { enabled: true, invocationLogs: false },
      traces: { enabled: false },
    },
  },
});
