// Only these game-defined events can reach GameAnalytics. Never relay arbitrary
// client JSON, headers, URLs, scores, level names or leaderboard credentials.
const MODES = new Set([
  "Tutorial", "Lessons", "FreeSkate", "TrickMatch", "DailySpot", "DailyRival", "DailyPractice",
  "BridgeRun", "NeonSplit", "PierRelay", "BridgeRunLine", "NeonSplitLine", "PierRelayLine", "Duel",
]);
const BOARDS = new Set([
  "Classic", "MintFlash", "Blackout", "KoiTide", "GhostTrack",
  "SunsetStrip", "Viper", "PitCrew", "Orbit", "Kraken",
]);
const RESULTS = new Set(["Miss", "First", "Best", "Tie", "Scored", "Clear", "Beat"]);
const ID = /^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/;
const MAX_BODY = 4096;
const MAX_BATCH = 24;
const MAX_AGE = 86400;
const HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type",
  "Access-Control-Max-Age": "3600",
  "Cache-Control": "no-store",
  "X-Content-Type-Options": "nosniff",
};

function reply(status) {
  return new Response(null, { status, headers: HEADERS });
}

function within(value, max) {
  return Number.isInteger(value) && value >= 0 && value <= max;
}

function validDesign(name, value) {
  if (typeof name !== "string" || name.length > 70) return false;
  const parts = name.split(":");
  const [kind, action, mode, result, delay] = parts;
  if (kind === "FirstTrick")
    return parts.length === 2 && MODES.has(action) && within(value, MAX_AGE);
  if (value !== undefined) return false;
  if (kind === "Board") return parts.length === 2 && BOARDS.has(action);
  if (kind === "Tutorial")
    return parts.length === 2 && ["RollBrake", "Ollie", "Flip", "Complete"].includes(action);
  if (kind !== "Run" || !MODES.has(mode)) return false;
  if (["Start", "Leave", "Reset"].includes(action)) return parts.length === 3;
  if (!RESULTS.has(result) || (result === "Beat" && mode !== "DailyRival")) return false;
  if (action === "Finish") return parts.length === 4;
  return action === "Retry" && parts.length === 5 && ["Within10s", "Later"].includes(delay);
}

function validBatch(data, platform) {
  if (!data || typeof data !== "object" || Object.keys(data).length !== 6) return false;
  const { player, session, number, build, os, events } = data;
  if (typeof player !== "string" || !ID.test(player) || typeof session !== "string" || !ID.test(session)
      || session === player || !within(number, 2147483647) || number === 0
      || typeof build !== "string" || !/^[0-9a-f]{7,12}$/.test(build)
      || !within(os, 99) || (platform === "webgl" ? os !== 2 : os < 1)
      || !Array.isArray(events) || !events.length || events.length > MAX_BATCH) return false;
  let lastAge = MAX_AGE;
  return events.every((event, index) => {
    if (!Array.isArray(event) || ![2, 3].includes(event.length)) return false;
    const [name, age, value] = event;
    if (!within(age, lastAge)) return false;
    lastAge = age;
    if (name === "user") return index === 0 && value === undefined;
    if (name === "session_end") return index === events.length - 1 && within(value, MAX_AGE);
    return validDesign(name, value);
  });
}

// The Collection API signs the exact UTF-8 bytes sent. Keys are Worker
// secrets, separate for each platform. No raw events or responses are logged.
async function post(keys, route, body) {
  const bytes = new TextEncoder();
  const key = await crypto.subtle.importKey("raw", bytes.encode(keys.secret),
    { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const json = JSON.stringify(body);
  const signature = await crypto.subtle.sign("HMAC", key, bytes.encode(json));
  const authorization = btoa(String.fromCharCode(...new Uint8Array(signature)));
  return fetch("https://api.gameanalytics.com/v2/" + keys.game + "/" + route, {
    method: "POST", redirect: "error", signal: AbortSignal.timeout(5000),
    headers: { "Content-Type": "application/json", Authorization: authorization },
    body: json,
  });
}

async function collect(data, platform, keys) {
  const base = { platform, os_version: platform + " " + data.os + ".0", sdk_version: "rest api v2",
    build: data.build, user_id: data.player };
  let now = Math.floor(Date.now() / 1000);
  if (data.events[0][0] === "user") {
    const init = await post(keys, "init", base);
    if (!init.ok) return reply(503);
    const config = await init.json();
    if (config.enabled !== true) return reply(503);
    if (Number.isInteger(config.server_ts)) now = config.server_ts;
  }
  const events = data.events.map(([name, age, value]) => {
    const fields = { ...base, v: 2, device: "unknown", manufacturer: platform === "ios" ? "apple" : "unknown",
      session_id: data.session, session_num: data.number, client_ts: now - age };
    if (name === "user") return { ...fields, category: "user" };
    if (name === "session_end") return { ...fields, category: "session_end", length: value };
    return { ...fields, category: "design", event_id: name, value };
  });
  const result = await post(keys, "events", events);
  if (!result.ok) {
    console.warn(JSON.stringify({ event: "collector_error", status: result.status, platform }));
    return reply(result.status === 400 ? 422 : 503);
  }
  // Godot Web treats a bodyless 204 as no response and retries the same batch.
  return Response.json({ accepted: true }, { headers: HEADERS });
}

async function handle(request, env) {
  const url = new URL(request.url);
  const platform = /^\/v1\/(ios|webgl)$/.exec(url.pathname)?.[1];
  if (!platform || url.search) return reply(404);
  if (request.method === "OPTIONS") return reply(204);
  if (!["GET", "POST"].includes(request.method)) return reply(405);
  const ip = request.headers.get("CF-Connecting-IP") || "missing";
  if (!(await env.BATCHES.limit({ key: ip })).success) return reply(429);
  const keys = platform === "ios"
    ? { game: env.GA_IOS_GAME_KEY, secret: env.GA_IOS_SECRET_KEY }
    : { game: env.GA_WEB_GAME_KEY, secret: env.GA_WEB_SECRET_KEY };
  const ready = /^[a-f0-9]{32}$/.test(keys.game) && /^[a-f0-9]{40}$/.test(keys.secret);
  // The game checks this only when a player explicitly chooses to share.
  if (request.method === "GET") return Response.json({ ready }, { headers: HEADERS });
  if (!ready) return reply(503);
  if (request.headers.get("Content-Type")?.split(";")[0].trim() !== "application/json") return reply(415);
  const size = Number(request.headers.get("Content-Length"));
  if (!within(size, MAX_BODY) || !size || request.headers.has("Content-Encoding")) return reply(413);
  let data;
  try {
    data = await request.json();
  } catch {
    return reply(400);
  }
  if (!validBatch(data, platform)) return reply(422);
  return collect(data, platform, keys);
}

export default {
  async fetch(request, env) {
    try {
      return await handle(request, env);
    } catch {
      console.warn(JSON.stringify({ event: "collector_unavailable" }));
      return reply(503);
    }
  },
};
