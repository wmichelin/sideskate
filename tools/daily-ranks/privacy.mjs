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
<small>Updated 1 January 2027</small>
<p>You can skate without an account. The game saves your skater, boards, settings, records, streak and personal Daily Spot replays on this device. On the web, these saves live in your browser.</p>
<h2>Android beta</h2>
<p>Google Groups and Google Play use your Google account to manage beta access. Only group owners can see the member list. The game uses a separate player code for Daily Spot rankings. The Google Play version and the standalone APK keep separate saves.</p>
<p>The Android game does not send play stats to GameAnalytics. You can play Daily Spot offline. Choose <strong>View rankings</strong> to connect to the rankings service.</p>
<h2>Optional play stats on iOS and Web</h2>
<p>Play stats start <strong>off</strong> on iOS and Web. When there’s no saved choice, we ask once at launch. Choose <strong>Sure!</strong> to share stats with GameAnalytics or <strong>No thanks</strong> to keep them off. You can play every mode either way.</p>
<p>We save a reminder on this device that we asked. It contains no ID and sends nothing. You can change your choice anytime in <strong>Settings → Play stats</strong>. Choose <strong>Share stats</strong> there to help us learn where players get stuck, retry or return. We use these patterns to improve tricks, levels and controls.</p>
<p>After you opt in we save your choice, the time and version of the notice you agreed to, a random ID for this installation, a session count and a session clock. We send the ID, session IDs and times, build, platform and major system or WebGL version, game modes, run outcomes, retries, time to a first trick, tutorial milestones and saved board graphics. These events exclude your name, exact scores, replay inputs, advertising IDs and rankings codes. The game does not connect stats to rankings or use them to track you across apps.</p>
<p>Cloudflare processes network information including your IP address to handle and rate-limit requests. Our relay checks events and sends them to <a href="https://www.gameanalytics.com/trust/privacy-faq" rel="noreferrer">GameAnalytics</a> for analysis. The relay has no player database. GameAnalytics can use the incoming connection to estimate a region, which may be the relay’s location. It keeps a shortened network address for about five days. The game never requests GPS access. GameAnalytics can retain events and player summaries for up to one year and keep non-identifying statistics longer for research, benchmarks and product improvement.</p>
<h2>Stop sharing or request your play stats</h2>
<p>Choose <strong>Settings → Play stats → Turn off</strong> to stop sharing and clear this device’s stats ID, session clock and unsent events. Already delivered events are separate. If you turn sharing on again you get a new ID. Each installation has its own setting.</p>
<p>For access or deletion, save your <strong>stats ID</strong> before turning off or clearing the app. Send it privately with the platform and request through TestFlight feedback. On the web you can also email <a href="mailto:privacy@gameanalytics.com">privacy@gameanalytics.com</a> to ask them to forward your request. The studio and game are called slashFM skateboarding. Include “Web” for the browser version. Keep your ID out of public comments.</p>
<h2>Daily Spot rankings</h2>
<p>Rankings start offline. Choose <strong>View rankings</strong> to load the board for a date. While rankings are open, changing dates or returning to the board can refresh the results. Choose <strong>Close</strong> to stop these requests. Earlier builds loaded rankings when you opened Daily Spot.</p>
<p>The game uses HTTPS to send ranking requests to our service on Cloudflare. Cloudflare processes connection details such as IP addresses to deliver requests and limit repeated traffic. The game database does not store your IP address. Cloudflare may process technical request information for operations and security.</p>
<h2>What you share</h2>
<p>When you post a score, the game sends the score, date, replay inputs and a player code. A replay contains game controls, with no camera or microphone recording. A random key stays on this device. It produces a different code for each date so that the service can recognize your result when you post, check rankings or remove a score.</p>
<p>The service stores a one-way digest of that daily code with your best posted score and submission time. Public top scores use generated names. Only the leading replay is kept for each day, and anyone can watch it when available. The game uses this data for rankings and playback. It does not use it for advertising or tracking across apps.</p>
<h2>Remove a posted score</h2>
<p>On the device and profile that posted it, open <strong>Daily Spot</strong>, select the date, choose <strong>View rankings</strong> and use <strong>Remove</strong> beside your score. Confirm with <strong>Remove score</strong>. This removes that day’s result and any associated leading replay from the active service. Local progress stays intact. Repeat for any other dates. Only today’s spot accepts new posts.</p>
<p>Remove results before clearing app data. Uninstalling the app or clearing website data can erase the local key you need to manage earlier posts. Never share your player key.</p>
<h2>How long results last</h2>
<p>The rankings cover today and the previous 89 UTC dates. A daily cleanup deletes older results. Cloudflare’s <a href="https://developers.cloudflare.com/d1/reference/time-travel/" rel="noreferrer">database recovery system</a> can retain backups for up to 30 more days. These copies are separate from the public rankings.</p>
<p>Local progress remains until you clear it from your device or browser. The store, TestFlight and the website hosting the game have their own privacy practices.</p>
<h2>Contact</h2>
<p>For privacy questions or help removing a score, email the developer of slashFM skateboarding at <a href="mailto:wmichelin@gmail.com">wmichelin@gmail.com</a>. Tell us which platform you use. On iOS you can also send private TestFlight feedback.</p>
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
