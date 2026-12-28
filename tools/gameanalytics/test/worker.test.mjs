import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createHmac, randomUUID } from "node:crypto";
import { Miniflare } from "miniflare";
import worker from "../worker.mjs";

const url = "https://stats.test/v1/";
const bindings = {
  BATCHES: { limit: async () => ({ success: true }) },
  GA_IOS_GAME_KEY: "a".repeat(32), GA_IOS_SECRET_KEY: "b".repeat(40),
  GA_WEB_GAME_KEY: "c".repeat(32), GA_WEB_SECRET_KEY: "d".repeat(40),
};

function sample() {
  return { player: randomUUID(), session: randomUUID(), number: 4, build: "b00bcaf", os: 18,
    events: [["user", 9], ["Run:Start:Tutorial", 8], ["FirstTrick:Tutorial", 3, 5],
      ["Tutorial:Complete", 3], ["Board:KoiTide", 1], ["session_end", 0, 9]] };
}

function request(data, platform = "ios", headers = {}) {
  const body = typeof data === "string" ? data : JSON.stringify(data);
  return new Request(url + platform, { method: "POST", body, headers: {
    "Content-Length": String(Buffer.byteLength(body)), "Content-Type": "application/json",
    "CF-Connecting-IP": "192.0.2.2", Authorization: "Bearer never-forward",
    Origin: "https://html-classic.itch.zone", ...headers } });
}

test("built Worker is closed when unconfigured and still answers browser preflight", async t => {
  const root = ".cloudflare/output/v1/workers/default";
  const config = JSON.parse(readFileSync(root + "/worker.config.json", "utf8"));
  const { mainModule } = config.manifest;
  const contents = readFileSync(root + "/bundle/" + mainModule, "utf8");
  config.manifest = { mainModule, modules: { [mainModule]: { type: "esm", contents } } };
  const runtime = new Miniflare({ workers: [{ config }], enableDevRegistry: false });
  t.after(() => runtime.dispose());
  for (const path of ["ios", "webgl"]) {
    const pre = await runtime.dispatchFetch(url + path, { method: "OPTIONS" });
    assert.equal(pre.status, 204);
    assert.equal(pre.headers.get("Access-Control-Allow-Origin"), "*");
    assert.match(pre.headers.get("Access-Control-Allow-Headers"), /Content-Type/i);
    const res = await runtime.dispatchFetch(url + path);
    assert.deepEqual(await res.json(), { ready: false });
    assert.equal((await runtime.dispatchFetch(url + path, { method: "POST", body: "{}" })).status, 503);
  }
  assert.equal((await runtime.dispatchFetch(url + "other")).status, 404);
});

for (const platform of ["ios", "webgl"]) {
  test(platform + " signs only vetted events, uses separate secrets and corrects event times", async t => {
    const game = platform === "ios" ? bindings.GA_IOS_GAME_KEY : bindings.GA_WEB_GAME_KEY;
    const secret = platform === "ios" ? bindings.GA_IOS_SECRET_KEY : bindings.GA_WEB_SECRET_KEY;
    const calls = [];
    t.mock.method(globalThis, "fetch", async (where, opts) => {
      calls.push({ where, opts });
      return Response.json({ enabled: true, server_ts: 1800000000 });
    });
    const batch = sample();
    if (platform === "webgl") batch.os = 2;
    assert.deepEqual(await (await worker.fetch(new Request(url + platform), bindings)).json(), { ready: true });
    assert.deepEqual(await (await worker.fetch(request(batch, platform), bindings)).json(), { accepted: true });
    assert.deepEqual(calls.map(c => c.where), ["init", "events"].map(s => "https://api.gameanalytics.com/v2/" + game + "/" + s));
    for (const { opts } of calls) {
      assert.deepEqual(opts.headers, { "Content-Type": "application/json",
        Authorization: createHmac("sha256", secret).update(opts.body).digest("base64") });
      assert.equal(opts.redirect, "error");
      assert.doesNotMatch(opts.body, /192\.0\.2|itch\.zone|never-forward/);
    }
    const payload = JSON.parse(calls[1].opts.body);
    assert.deepEqual(payload.map(e => e.category), ["user", "design", "design", "design", "design", "session_end"]);
    assert.equal(payload[2].value, 5);
    assert.equal(payload[2].client_ts, 1799999997);
    assert.equal(payload[2].platform, platform);
    assert.equal(payload[2].sdk_version, "rest api v2");
    assert.equal(payload[2].user_id, batch.player);
    assert.equal(payload[2].session_id, batch.session);
    assert.equal(payload[2].session_num, 4);
    assert.equal(payload[2].build, batch.build);
    assert.equal(payload[5].length, 9);
    batch.events = [["Run:Finish:BridgeRun:Best", 2], ["Run:Retry:BridgeRun:Best:Within10s", 0]];
    assert.deepEqual(await (await worker.fetch(request(batch, platform), bindings)).json(), { accepted: true });
    assert.equal(calls.length, 3);
    assert.equal(JSON.parse(calls[2].opts.body)[1].event_id, batch.events[1][0]);
    batch.events = [["Run:Start:DailyRival", 21], ["Run:Finish:DailyRival:Beat", 1],
      ["Run:Retry:DailyRival:Beat:Within10s", 0], ["Run:Start:DailySpot", 0]];
    const result = await worker.fetch(request(batch, platform), bindings);
    assert.equal(result.status, 200);
    assert.deepEqual(JSON.parse(calls[3].opts.body).map(event => event.event_id), batch.events.map(e => e[0]));
  });
}

test("malformed or identifying data never reaches the collector", async t => {
  const outbound = t.mock.method(globalThis, "fetch", async () => new Response());
  const full = sample();
  for (const patch of [{ player: "someone@example.test" }, { session: full.player }, { number: 0 },
    { build: "my-device" }, { os: 3.5 }, { token: "" }, { events: [] }, { events: Array(25).fill(["Board:KoiTide", 0]) },
    ...[[["user", 0], ["user", 0]], [["Board:Alice", 1]], [["Run:Finish:DailySpot:Beat", 0]], [["Run:Start:MyUsername", 0]], [["user", -1]],
      [["session_end", 1, 20], ["Tutorial:Flip", 0]], [["Tutorial:Flip", 3, 8]], [["FirstTrick:FreeSkate", 2, -5]],
      [["Run:Retry:DailySpot:Best:Any", 2]], [["Run:Finish:TrickMatch:Miss", 3], ["Board:Orbit", 9]],
      [["session_end", 0, "100"]], [["Tutorial:Complete", 0, null]]].map(events => ({ events }))]) {
    assert.equal((await worker.fetch(request({ ...full, ...patch }), bindings)).status, 422, JSON.stringify(patch));
  }
  for (const [req, status] of [[request(full, "webgl"), 422], [request(full, "webgl?x"), 404],
    [request("{"), 400], [request(" ".repeat(4097)), 413], [request(full, "ios", { "Content-Encoding": "gzip" }), 413],
    [request(full, "ios", { "Content-Type": "text/plain" }), 415],
    [new Request(url + "ios", { method: "DELETE" }), 405]]) {
    assert.equal((await worker.fetch(req, bindings)).status, status);
  }
  const limited = { ...bindings, BATCHES: { limit: async () => ({ success: false }) } };
  assert.equal((await worker.fetch(request(full), limited)).status, 429);
  assert.equal(outbound.mock.callCount(), 0);
});

test("collector errors stay private and disabled init prevents delivery", async t => {
  const outbound = t.mock.method(globalThis, "fetch", async () => Response.json({ enabled: false }));
  assert.equal((await worker.fetch(request(sample()), bindings)).status, 503);
  assert.equal(outbound.mock.callCount(), 1);
  const pending = request({ ...sample(), events: [["Run:Start:PierRelay", 0]] });
  outbound.mock.mockImplementation(async () => new Response("private", { status: 400 }));
  const bad = await worker.fetch(pending.clone(), bindings);
  assert.equal(bad.status, 422);
  assert.equal(await bad.text(), "");
  outbound.mock.mockImplementation(async () => { throw Error("private"); });
  assert.equal((await worker.fetch(pending, bindings)).status, 503);
});
