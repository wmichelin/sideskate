// A fixed, public explanation of the game service. Visiting it never queries a
// leaderboard or embeds a player's result, identifier or authorization header.
const page = `<!doctype html>
<html lang="en">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Privacy • slashFM skateboarding</title>
<style>
:root{color-scheme:dark;font:1.08rem/1.62 system-ui,sans-serif;color:#fffaed;background:#110e2b}
main{max-width:41rem;margin:auto;padding:clamp(1rem,5vw,4rem) 1rem}
h1{font-size:clamp(2rem,6vw,3.6rem);line-height:1.05;margin:1rem 0}
h2{font-size:1.28rem;line-height:1.3;color:#6cffe2;margin:1.7rem 0 .4rem}
p{margin:.5rem 0 1rem}small{color:#d2cde1}strong,header{color:#ffda68}header{font-weight:750}
a{color:#6cffe2;text-underline-offset:.2em}
</style>
<main>
<header>slashFM skateboarding</header>
<h1>Privacy policy</h1>
<small>Game version 1.0.0 · Updated 27 December 2026</small>
<p>You can skate without an account. The game saves your skater, boards, settings, records, streak and personal Daily Spot replays on this device. On the web, these saves live in your browser.</p>
<h2>When you go online</h2>
<p>Daily Spot starts offline. Choose <strong>View rankings</strong> to load the board for a date. While rankings are open, changing dates or returning to the board can refresh the results. Choose <strong>Close</strong> to stop these requests. Earlier builds loaded rankings when you opened Daily Spot.</p>
<p>Our rankings service runs on Cloudflare. It processes connection details such as IP addresses to deliver requests and limit repeated traffic. The game database does not store your IP address. Cloudflare may process technical request information for operations and security.</p>
<h2>What you share</h2>
<p>When you post a score, the game sends the score, date, replay inputs and a player code. A replay contains game controls, with no camera or microphone recording. A random key stays on this device. It produces a different code for each date so that the service can recognize your result when you post, check rankings or remove a score.</p>
<p>The service stores a one-way digest of that daily code with your best posted score and submission time. Public top scores use generated names. Only the leading replay is kept for each day, and anyone can watch it when available. The game uses this data for rankings and playback. It does not use it for advertising or tracking across apps.</p>
<h2>Remove a posted score</h2>
<p>On the device and profile that posted it, open <strong>Daily Spot</strong>, select the date, choose <strong>View rankings</strong> and use <strong>Remove</strong> beside your score. Confirm with <strong>Remove score</strong>. This removes that day’s result and any associated leading replay from the active service. Local progress stays intact. Repeat for any other dates. Only today’s spot accepts new posts.</p>
<p>Remove results before clearing app data. Uninstalling the app or clearing website data can erase the local key you need to manage earlier posts. For help during testing, use the feedback option for slashFM skateboarding in TestFlight. Never share your player key.</p>
<h2>How long results last</h2>
<p>The rankings cover today and the previous 89 UTC dates. A daily cleanup deletes older results. Cloudflare’s <a href="https://developers.cloudflare.com/d1/reference/time-travel/" rel="noreferrer">database recovery system</a> can retain backups for up to 30 more days. These copies are separate from the public rankings.</p>
<p>Local progress remains until you clear it from your device or browser. The store, TestFlight and the website hosting the game have their own privacy practices.</p>
</main>
</html>`;

export function privacyPage(method) {
  return new Response(method === "HEAD" ? null : page, { headers: {
    "Content-Type": "text/html; charset=UTF-8",
    "Cache-Control": "public, max-age=300",
    "Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'",
    "Referrer-Policy": "no-referrer",
    "X-Content-Type-Options": "nosniff",
  } });
}
