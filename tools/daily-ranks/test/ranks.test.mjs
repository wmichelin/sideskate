import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import test, { after, before, beforeEach } from "node:test";
import { Miniflare } from "miniflare";

const day = Math.floor(Date.now() / 86_400_000);
const api = "https://example.test/v1/spots/";
const root = ".cloudflare/output/v1/workers/default";
const config = JSON.parse(readFileSync(root + "/worker.config.json", "utf8"));
const mainModule = config.manifest.mainModule;
const contents = readFileSync(root + "/bundle/" + mainModule, "utf8");
config.manifest = { mainModule, modules: { [mainModule]: { type: "esm", contents } } };
const model = new Miniflare({ workers: [{ config }], enableDevRegistry: false });
let db;
before(async () => {
  db = await model.getD1Database("DB");
  const migration = readFileSync("migrations/0001_scores.sql", "utf8");
  for (const query of migration.split(";")) if (query.trim()) await db.prepare(query).run();
});
beforeEach(async () => {
  await db.batch([db.prepare("DELETE FROM leaders"), db.prepare("DELETE FROM scores")]);
});
after(() => model.dispose());

function tape(score, frames = 65, date = day) {
  const bytes = Buffer.alloc(12 + 24 * frames);
  bytes.write("DS01");
  bytes.writeUInt32LE(date, 4);
  bytes.writeUInt32LE(score, 8);
  for (let i = 12; i < bytes.length; i += 24) {
    bytes.writeFloatLE(1.0, i);
    bytes[i + 20] = i < 12 + 16 * 24 ? 4 : i === 12 + 16 * 24 ? 8 : 0;
    bytes[i + 23] = 1;
  }
  return bytes;
}

function request(player, data, date = day, method = data ? "POST" : "GET") {
  const headers = { "Content-Type": "application/json", "CF-Connecting-IP": "192.0.2." + (player ? player.charCodeAt(0) : 1) };
  if (player) headers.Authorization = "Bearer " + player.repeat(64);
  return model.dispatchFetch(api + date, { method, headers,
    body: data ? JSON.stringify(data) : undefined });
}

async function withdraw(player, date = day) {
  const response = await request(player, undefined, date, "DELETE");
  assert.equal(response.status, 200);
  const data = await response.json();
  assert.equal(data.day, date);
  assert.equal(data.name, "");
  assert.equal(data.score, 0);
  assert.equal(data.rank, 0);
  assert.equal(data.canRemove, true);
  assert.equal(data.replayAvailable, data.replay !== "");
  return data;
}

async function post(player, score, frames) {
  const replay = tape(score, frames).toString("base64");
  const response = await request(player, { score, replay });
  assert.equal(response.status, 200);
  return response.json();
}

test("reads need no player key and return an empty board before the first score", async () => {
  const response = await request();
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { day, name: "", score: 0, rank: 0,
    canRemove: true, replayAvailable: false, replay: "", top: [] });
  assert.equal(response.headers.get("Cache-Control"), "no-store");
  const cors = await model.dispatchFetch(api + day, { method: "OPTIONS" });
  assert.equal(cors.status, 204);
  assert.equal(cors.headers.get("Access-Control-Allow-Origin"), "*");
  assert.match(cors.headers.get("Access-Control-Allow-Headers"), /Authorization/);
  assert.match(cors.headers.get("Access-Control-Allow-Methods"), /DELETE/);
});

test("a runner can submit, improve and tie, and the board retains only the winner's replay", async () => {
  const initial = await post("a", 500);
  assert.equal(initial.rank, 1);
  assert.equal(initial.canRemove, true);
  assert.equal(initial.replayAvailable, true);
  assert.equal(initial.top[0].name, initial.name);
  assert.match(initial.name, /^[A-Za-z]+ [A-Za-z]+ [A-F0-9]{4}$/);
  assert.equal(initial.replay, tape(500).toString("base64"));
  assert.deepEqual(await post("a", 490), initial);
  assert.deepEqual(await post("a", 500, 70), initial);
  const second = await post("b", 500, 81);
  assert.equal(second.rank, 2);
  assert.equal(second.replay, initial.replay);
  const better = await post("b", 1500, 1200);
  assert.equal(better.rank, 1);
  assert.equal(better.replay, tape(1500, 1200).toString("base64"));
  assert.equal(better.top.length, 2);
  const personal = await (await request("a")).json();
  assert.equal(personal.rank, 2);
  assert.equal(personal.score, 500);
  assert.equal(personal.name, initial.name);
  assert.equal((await db.prepare("SELECT count(*) AS n FROM leaders").first()).n, 1);
  assert.equal((await db.prepare("SELECT count(*) AS n FROM scores").first()).n, 2);
  const anonymous = await (await request()).json();
  assert.equal(anonymous.name, "");
  assert.equal(anonymous.rank, 0);
  assert.deepEqual(anonymous.top, better.top);
  assert.equal(anonymous.replay, better.replay);
  assert(!JSON.stringify(anonymous).includes("a".repeat(64)));
});

test("carving replays coexist with old clients and existing scores", async () => {
  const url = api + day + "?replay=DS02";
  const first = await post("a", 500);
  assert.equal((await (await model.dispatchFetch(url)).json()).replay, first.replay);
  const bytes = tape(600);
  bytes.write("DS02");
  const replay = bytes.toString("base64");
  const headers = { "Content-Type": "application/json", Authorization: "Bearer " + "b".repeat(64) };
  const response = await model.dispatchFetch(url, { method: "POST", headers,
    body: JSON.stringify({ score: 600, replay }) });
  assert.equal(response.status, 200);
  assert.equal((await response.json()).replay, replay);
  const legacy = await (await request("a")).json();
  assert.equal(legacy.rank, 2);
  assert.equal(legacy.replayAvailable, false);
  assert.equal(legacy.replay, "");
  const current = await (await model.dispatchFetch(url)).json();
  assert.deepEqual(legacy.top, current.top);
  assert.equal(current.replayAvailable, true);
  assert.equal(current.replay, replay);
  bytes.write("DS03");
  assert.equal((await request("b", { score: 600, replay: bytes.toString("base64") })).status, 422);
});

test("closed days stay readable without allowing backdated or future posts", async () => {
  assert.equal((await request("a", { score: 5 }, day - 1)).status, 409);
  assert.equal((await request("a", undefined, day - 1)).status, 200);
  assert.equal((await request("a", undefined, day - 90)).status, 404);
  assert.equal((await request("a", undefined, day + 1)).status, 404);
  assert.equal((await request(null, { score: 5 })).status, 401);
  assert.equal((await request("short")).status, 401);
});

test("malformed DS01 inputs, header mismatches, invalid scores and large bodies fail closed", async () => {
  const invalid = [tape(900), tape(1200, 2, day - 1), tape(1200, 1201)];
  for (const [offset, value] of [[0, 1], [32, 128], [33, 1], [33, 16], [34, 10], [35, 3]]) {
    const run = tape(1200);
    run[offset] = value;
    invalid.push(run);
  }
  for (const v of [NaN, 1.1, -Infinity]) {
    const run = tape(1200);
    run.writeFloatLE(v, 36);
    invalid.push(run);
  }
  for (const malformed of invalid) {
    const response = await request("c", { score: 1200, replay: malformed.toString("base64") });
    assert.equal(response.status, 422);
  }
  assert.equal((await request("c", { score: 1, replay: "a".repeat(40000) })).status, 413);
  assert.equal((await request("c", { score: 0, replay: tape(0).toString("base64") })).status, 422);
  assert.equal((await request("c", { score: 1.25, replay: "oops" })).status, 422);
  assert.equal((await (await request("c")).json()).rank, 0);
});

test("the full ranking includes players below the top ten and better scores replace their own spot", async () => {
  await post("a", 500);
  await post("b", 1500);
  const ids = ["d", "e", "f", "0", "1", "2", "3", "4", "5"];
  await Promise.all(ids.map((id, i) => post(id, 600 + i)));
  const data = await (await request("a")).json();
  assert.equal(data.rank, 11);
  assert.equal(data.top.length, 10);
  assert.equal(data.top[0].score, 1500);
  assert.equal(data.top[9].score, 600);
  await Promise.all([post("a", 1700), post("a", 2000)]);
  const up = await (await request("a")).json();
  assert.equal(up.rank, 1);
  assert.equal(up.score, 2000);
  assert.equal(up.replay, tape(2000).toString("base64"));
  const removed = await withdraw("5");
  assert.equal(removed.top.length, 10);
  assert.equal(removed.replay, up.replay);
  assert.equal(removed.top.at(-1).score, 600);
  assert.equal((await (await request("d")).json()).rank, 10);
});

test("out-of-order ties choose the same runner for the top row and the replay", async () => {
  const first = await post("b", 3500, 110);
  const second = await post("a", 3500, 111);
  assert.equal(first.rank, 1);
  const runnerUp = second.rank === 2 ? "a" : "b";
  // Simulate a third upload already in transit while both writes committed.
  await db.batch([
    db.prepare("UPDATE scores SET reached = reached + 60000 WHERE score = 3500"),
    db.prepare("UPDATE leaders SET reached = reached + 60000 WHERE score = 3500"),
  ]);
  const earlier = await post(runnerUp, 3500, 95);
  assert.equal(earlier.rank, 1);
  assert.equal(earlier.top[0].name, earlier.name);
  assert.equal(earlier.replay, tape(3500, 95).toString("base64"));
});

test("excessive writes are rate limited but the leaderboard stays readable", async () => {
  const responses = await Promise.all(Array.from({ length: 24 }, () => request("8", { score: 0 })));
  assert(responses.some(response => response.status === 429));
  assert.equal((await request("8", undefined, day, "DELETE")).status, 429);
  assert.equal((await request("8")).status, 200);
});

test("expiration removes old scores and replays while keeping days still in the archive", async () => {
  await post("0", 5000);
  const runtime = await model.getWorker();
  await runtime.scheduled({ scheduledTime: (day + 89) * 86_400_000, cron: "17 0 * * *" });
  assert.equal((await db.prepare("SELECT count(*) AS n FROM scores").first()).n, 1);
  assert.equal((await db.prepare("SELECT count(*) AS n FROM leaders").first()).n, 1);
  await runtime.scheduled({ scheduledTime: (day + 90) * 86_400_000, cron: "17 0 * * *" });
  assert.equal((await db.prepare("SELECT count(*) AS n FROM scores").first()).n, 0);
  assert.equal((await db.prepare("SELECT count(*) AS n FROM leaders").first()).n, 0);
});

test("withdrawal is authenticated, scoped to the caller and safe to retry", async () => {
  const best = await post("6", 1900);
  for (const key of [null, "short", "z", "F"]) {
    assert.equal((await request(key, undefined, day, "DELETE")).status, 401);
  }
  assert.equal((await request("6", { player: "7", day }, day, "DELETE")).status, 400);
  assert.equal((await request("6", undefined, day, "PUT")).status, 405);
  const stranger = await withdraw("7");
  assert.deepEqual(stranger.top, best.top);
  assert.equal(stranger.replay, best.replay);
  assert.deepEqual(await (await request("6")).json(), best);
  const empty = await withdraw("6");
  assert.deepEqual(empty.top, []);
  assert.equal(empty.replayAvailable, false);
  assert.deepEqual(await withdraw("6"), empty);
  assert.deepEqual(await (await request("6")).json(), empty);
  assert.equal((await db.prepare("SELECT count(*) AS n FROM leaders").first()).n, 0);
  assert.equal((await db.prepare("SELECT count(*) AS n FROM scores").first()).n, 0);
});

test("only the actual leader can restore a missing replay, retaining the original tie break", async () => {
  await post("0", 3000);
  const promoted = await post("1", 2000);
  const previous = await db.prepare("SELECT reached FROM scores WHERE score = 2000").first();
  const removed = await withdraw("0");
  assert.deepEqual(removed.top, [{ score: 2000, name: promoted.name }]);
  assert.equal(removed.replayAvailable, false);
  assert.equal((await (await request("1")).json()).rank, 1);
  // The incoming JSON never gets to control persistence or availability flags.
  const forged = await request("2", { score: 1000, replay: tape(1000).toString("base64"),
    canRemove: false, replayAvailable: "true", withdraw: true });
  assert.equal(forged.status, 200);
  const lower = await forged.json();
  assert.equal(lower.rank, 2);
  assert.equal(lower.canRemove, true);
  assert.equal(lower.replayAvailable, false);
  assert.equal(lower.replay, "");
  assert.equal((await post("1", 1800)).replayAvailable, false);
  const tied = await post("3", 2000);
  assert.equal(tied.rank, 2);
  assert.equal(tied.replayAvailable, false);
  assert.equal((await db.prepare("SELECT count(*) AS n FROM leaders").first()).n, 0);
  const restored = await post("1", 2000, 70);
  assert.equal(restored.rank, 1);
  assert.equal(restored.replayAvailable, true);
  assert.equal(restored.replay, tape(2000, 70).toString("base64"));
  assert.deepEqual(await db.prepare("SELECT reached FROM leaders").first(), previous);
  assert.deepEqual(await post("1", 2000, 71), restored);
  const other = await withdraw("1");
  assert.equal(other.replayAvailable, false);
  const better = await post("2", 2400);
  assert.equal(better.replay, tape(2400).toString("base64"));
  assert.equal(better.rank, 1);
});

test("ties at the same time break by player digest after the top score is removed", async () => {
  await post("0", 3000);
  const first = await post("1", 1000);
  await post("2", 1000);
  await db.prepare("UPDATE scores SET reached = 1 WHERE score = 1000").run();
  const result = await withdraw("0");
  const [winner, runnerUp] = result.top[0].name === first.name ? ["1", "2"] : ["2", "1"];
  assert.equal(result.replayAvailable, false);
  assert.equal((await post(runnerUp, 1000, 67)).replayAvailable, false);
  const restored = await post(winner, 1000, 68);
  assert.equal(restored.rank, 1);
  assert.equal(restored.replay, tape(1000, 68).toString("base64"));
  assert.deepEqual(restored.top, result.top);
});

test("archived results can be removed only inside the 90-day window and for that day's key", async () => {
  const current = await post("4", 800);
  const oldest = day - 89;
  // Historic scores can no longer be posted. Seed the same digest as a past submission.
  for (const date of [oldest, oldest - 1]) {
    const digest = createHash("sha256").update(date + "/Bearer " + "5".repeat(64)).digest("hex");
    await db.batch([
      db.prepare("INSERT INTO scores VALUES (?, ?, 1800, 1)").bind(date, digest),
      db.prepare("INSERT INTO leaders VALUES (?, ?, 1800, 1, ?)").bind(date, digest, tape(1800, 65, date).toString("base64")),
    ]);
  }
  for (const date of [oldest - 1, day + 1]) {
    assert.equal((await request("5", undefined, date, "DELETE")).status, 404);
  }
  const other = await withdraw("4", oldest);
  assert.equal(other.top.length, 1);
  assert.equal(other.replay, tape(1800, 65, oldest).toString("base64"));
  assert.equal((await withdraw("5", oldest)).top.length, 0);
  assert.deepEqual(await (await request("4")).json(), current);
  for (const table of ["scores", "leaders"]) {
    assert.deepEqual((await db.prepare(`SELECT day FROM ${table} ORDER BY day`).all()).results,
      [{ day: oldest - 1 }, { day }]);
  }
});

test("a concurrent new high score survives another player's withdrawal", async () => {
  await post("9", 500);
  await Promise.all([withdraw("9"), post("e", 1200)]);
  const board = await (await request("e")).json();
  assert.equal(board.rank, 1);
  assert.equal(board.top.length, 1);
  assert.equal(board.replay, tape(1200).toString("base64"));
  assert.equal(board.replayAvailable, true);
});

test("a failed delete rolls back both the score and its replay", async () => {
  const before = await post("f", 2750);
  await db.prepare("CREATE TRIGGER reject_delete BEFORE DELETE ON scores BEGIN SELECT RAISE(ABORT, 'test'); END").run();
  try {
    const failed = await request("f", undefined, day, "DELETE");
    assert.equal(failed.status, 503);
    assert.deepEqual(await failed.json(), { error: "Rankings unavailable." });
    assert.deepEqual(await (await request("f")).json(), before);
  } finally {
    await db.prepare("DROP TRIGGER reject_delete").run();
  }
});

test("the public privacy page is static and describes controls to withdraw a result", async () => {
  const url = "https://example.test/privacy";
  const response = await model.dispatchFetch(url + "?person=do-not-show");
  assert.equal(response.status, 200);
  assert.match(response.headers.get("Content-Type"), /^text\/html/);
  assert.match(response.headers.get("Content-Security-Policy"), /default-src 'none'/);
  assert.equal(response.headers.get("Set-Cookie"), null);
  const page = await response.text();
  for (const key of ["slashFM skateboarding", "View rankings", "Remove score", "89 UTC", "IP address", "GameAnalytics", "Play stats", "ask once", "Sure!", "No thanks", "contains no ID", "Share stats", "Turn off", "stats ID", "one year"]) {
    assert.ok(page.includes(key));
  }
  assert.match(page, /Android game does not send play stats to GameAnalytics/);
  assert.match(page, /HTTPS to send ranking requests/);
  assert.match(page, /href="mailto:wmichelin@gmail\.com"/);
  assert.doesNotMatch(page, /do-not-show|<script|<iframe|<form/);
  assert.equal(await (await model.dispatchFetch(url, { method: "HEAD" })).text(), "");
  assert.equal((await model.dispatchFetch(url, { method: "POST" })).status, 404);
});
