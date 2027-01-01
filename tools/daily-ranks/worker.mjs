import { privacyPage } from "./privacy.mjs";

const DAY_MS = 86_400_000;
const HISTORY = 90;
const MAX_BODY = 40_000;
const HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, DELETE, OPTIONS",
  "Access-Control-Allow-Headers": "Authorization, Content-Type",
  "Access-Control-Max-Age": "3600",
  "Cache-Control": "no-store",
  "X-Content-Type-Options": "nosniff",
};

function error(status, message) {
  return Response.json({ error: message }, { status, headers: HEADERS });
}

// Mirror DailyRun's DS01 and DS02 input formats. This bounds public data. The actual
// physics and final bank are checked by the game when someone watches the line.
export function validRun(day, score, replay) {
  if (!Number.isInteger(score) || score < 1 || score > 50_000_000) return false;
  if (typeof replay !== "string" || replay.length < 48 || replay.length > 38_416
      || (replay.length - 16) % 32 !== 0 || /[^A-Za-z0-9+/]/.test(replay)) return false;
  const ticks = (replay.length - 16) / 32;
  if (score > 1000 * ticks * ticks) return false;
  const bytes = Uint8Array.fromBase64(replay);
  const data = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  if (![0x31305344, 0x32305344].includes(data.getUint32(0, true)) || data.getUint32(4, true) !== day
      || data.getUint32(8, true) !== score) return false;
  for (let i = 12; i < bytes.length; i += 24) {
    for (let j = i; j < i + 20; j += 4) {
      const v = data.getFloat32(j, true);
      if (!Number.isFinite(v) || Math.abs(v) > 1) return false;
    }
    if (bytes[i + 20] > 127 || bytes[i + 21] === 1 || bytes[i + 21] > 15
        || bytes[i + 22] > 9 || bytes[i + 23] > 2) return false;
  }
  // An idle first frame could never start the Daily Spot clock.
  return data.getFloat32(12, true) !== 0 || data.getFloat32(16, true) !== 0
    || (bytes[32] & 4) !== 0 || bytes[33] !== 0;
}

const COLORS = ["Gold", "Ruby", "Sky", "Slate", "Teal", "Plum", "Red", "Mint"];
const ANIMALS = ["Fox", "Moth", "Hawk", "Lynx", "Eel", "Crow", "Cat", "Bee"];

function alias(player) {
  const a = COLORS[parseInt(player[0], 16) % COLORS.length];
  const b = ANIMALS[parseInt(player[1], 16) % ANIMALS.length];
  return a + " " + b + " " + player.slice(2, 6).toUpperCase();
}

async function playerID(day, bearer) {
  const bytes = new TextEncoder().encode(day + "/" + bearer);
  return new Uint8Array(await crypto.subtle.digest("SHA-256", bytes)).toHex();
}

const RANKED = `SELECT day, player, score, reached FROM scores
  WHERE day = ? ORDER BY score DESC, reached, player`;

async function board(db, day, player, run, withdraw) {
  const queries = [];
  if (withdraw) {
    queries.push(
      db.prepare("DELETE FROM leaders WHERE day = ? AND player = ?").bind(day, player),
      db.prepare("DELETE FROM scores WHERE day = ? AND player = ?").bind(day, player),
    );
  } else if (run) {
    const { score, replay } = run;
    const reached = Date.now();
    // D1 batch is atomic. Equal scores keep the earliest submission. The
    // private player digest breaks ties between identical millisecond stamps.
    queries.push(db.prepare(`INSERT INTO scores (day, player, score, reached) VALUES (?, ?, ?, ?)
      ON CONFLICT(day, player) DO UPDATE SET score = excluded.score, reached = excluded.reached
      WHERE excluded.score > scores.score
        OR (excluded.score = scores.score AND excluded.reached < scores.reached)`).bind(day, player, score, reached));
    // A withdrawal can leave scores without a tape. Use the actual top row,
    // including its original time when that runner resubmits an equal score.
    queries.push(db.prepare(`INSERT INTO leaders (day, player, score, reached, replay)
      SELECT day, player, score, reached, ? FROM (${RANKED} LIMIT 1)
      WHERE player = ? AND score = ?
      ON CONFLICT(day) DO UPDATE SET player = excluded.player, score = excluded.score,
        reached = excluded.reached, replay = excluded.replay
      WHERE (leaders.player, leaders.score, leaders.reached) != (excluded.player, excluded.score, excluded.reached)`)
      .bind(replay, day, player, score));
  }
  queries.push(
    db.prepare(`${RANKED} LIMIT 10`).bind(day),
    db.prepare(`SELECT me.score, 1 + (SELECT COUNT(*) FROM scores s WHERE s.day = me.day
      AND (s.score > me.score OR (s.score = me.score AND (s.reached, s.player) < (me.reached, me.player))))
      AS rank FROM scores me WHERE me.day = ? AND me.player = ?`).bind(day, player),
    db.prepare(`SELECT replay FROM (${RANKED} LIMIT 1) JOIN leaders USING (day, player, score, reached)`).bind(day),
  );
  const [leaders, personal, tape] = (await db.batch(queries)).slice(-3);
  const me = personal.results[0];
  return {
    day,
    top: leaders.results.map(row => ({ name: alias(row.player), score: row.score })),
    name: me ? alias(player) : "",
    rank: me?.rank ?? 0,
    score: me?.score ?? 0,
    canRemove: true,
    replayAvailable: tape.results.length === 1,
    replay: tape.results[0]?.replay ?? "",
  };
}

async function handle(request, env) {
  const url = new URL(request.url);
  const path = url.pathname;
  if (path === "/privacy" && (request.method === "GET" || request.method === "HEAD")) {
    return privacyPage(request.method);
  }
  const match = path.match(/^\/v1\/spots\/(\d{5})$/);
  if (!match) return error(404, "Unknown spot.");
  if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: HEADERS });
  const post = request.method === "POST";
  const withdraw = request.method === "DELETE";
  const write = post || withdraw;
  if (!write && request.method !== "GET") return error(405, "Unsupported method.");
  const day = Number(match[1]);
  const today = Math.floor(Date.now() / DAY_MS);
  if (day > today || day <= today - HISTORY) return error(404, "Rankings unavailable for this day.");
  if (post && day !== today) return error(409, "This spot has closed.");
  // Only the edge limiter uses the address. No identity, IP or input is logged.
  const limiter = write ? env.WRITES : env.READS;
  const key = request.headers.get("CF-Connecting-IP") ?? "local";
  if (!(await limiter.limit({ key })).success) return error(429, "Slow down and retry.");
  const auth = request.headers.get("Authorization");
  if ((write || auth !== null) && !/^Bearer [a-f0-9]{64}$/.test(auth)) return error(401, "Missing player key.");
  if (withdraw && request.body !== null) return error(400, "Withdrawal requires an empty body.");
  const player = auth ? await playerID(day, auth) : "";
  let run = null;
  if (post) {
    if (request.headers.get("Content-Type")?.split(";")[0].trim() !== "application/json")
      return error(415, "JSON required.");
    const size = Number(request.headers.get("Content-Length"));
    if (!Number.isInteger(size) || size <= 0 || size > MAX_BODY || request.headers.has("Content-Encoding"))
      return error(413, "Invalid body size.");
    try {
      run = await request.json();
    } catch {
      return error(400, "Invalid JSON.");
    }
    if (!run || !validRun(day, run.score, run.replay)) return error(422, "Invalid score or replay.");
  }
  const result = await board(env.DB, day, player, run, withdraw);
  // An older game rejects the entire board if it receives an unfamiliar tape.
  // Keep ranks and scores available even when that client cannot watch the run.
  if (result.replayAvailable && url.searchParams.get("replay") !== "DS02"
      && atob(result.replay.slice(0, 8)).startsWith("DS02")) {
    result.replayAvailable = false;
    result.replay = "";
  }
  return Response.json(result, { headers: HEADERS });
}

export default {
  async fetch(request, env) {
    try {
      return await handle(request, env);
    } catch {
      console.error(JSON.stringify({ event: "daily_ranks_unavailable" }));
      return error(503, "Rankings unavailable.");
    }
  },
  async scheduled(controller, env) {
    const oldest = Math.floor(controller.scheduledTime / DAY_MS) - HISTORY;
    await env.DB.batch([
      env.DB.prepare("DELETE FROM scores WHERE day <= ?").bind(oldest),
      env.DB.prepare("DELETE FROM leaders WHERE day <= ?").bind(oldest),
    ]);
  },
};
