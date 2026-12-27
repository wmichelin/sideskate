import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test, { after, before } from "node:test";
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

function request(player, data, date = day) {
  const headers = { "Content-Type": "application/json", "CF-Connecting-IP": "192.0.2." + (player ? player.charCodeAt(0) : 1) };
  if (player) headers.Authorization = "Bearer " + player.repeat(64);
  return model.dispatchFetch(api + date, { method: data ? "POST" : "GET", headers,
    body: data ? JSON.stringify(data) : undefined });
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
  assert.deepEqual(await response.json(), { day, name: "", score: 0, rank: 0, replay: "", top: [] });
  assert.equal(response.headers.get("Cache-Control"), "no-store");
  const cors = await model.dispatchFetch(api + day, { method: "OPTIONS" });
  assert.equal(cors.status, 204);
  assert.equal(cors.headers.get("Access-Control-Allow-Origin"), "*");
  assert.match(cors.headers.get("Access-Control-Allow-Headers"), /Authorization/);
});

test("a runner can submit, improve and tie, and the board retains only the winner's replay", async () => {
  const initial = await post("a", 500);
  assert.equal(initial.rank, 1);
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
  assert.equal((await request("8")).status, 200);
});

test("expiration removes old scores and replays while keeping days still in the archive", async () => {
  const runtime = await model.getWorker();
  await runtime.scheduled({ scheduledTime: (day + 89) * 86_400_000, cron: "17 0 * * *" });
  assert.equal((await db.prepare("SELECT count(*) AS n FROM scores").first()).n, 11);
  await runtime.scheduled({ scheduledTime: (day + 90) * 86_400_000, cron: "17 0 * * *" });
  assert.equal((await db.prepare("SELECT count(*) AS n FROM scores").first()).n, 0);
  assert.equal((await db.prepare("SELECT count(*) AS n FROM leaders").first()).n, 0);
});
