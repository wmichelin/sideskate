# Optional play stats for slashFM skateboarding

The iOS and Web releases send small, separate batches after a player opts in.
This stateless Worker validates the batch and signs a fresh payload for the
[GameAnalytics Collection API](https://docs.gameanalytics.com/event-tracking-and-integrations/sdks-and-collection-api/api/setup/).
It has no access to the Daily Spot database, rankings, passwords or replay files.

## Deployment

Use the pinned cf CLI in this directory. Tests build the actual Worker and
exercise it in Miniflare and against a simulated collector. They never contact
a game in GameAnalytics.

```sh
npm ci
export PATH="$PWD/node_modules/.bin:$PATH"
npm test
cf deploy --dry-run
```

In GameAnalytics use the separate iOS and Browser (WebGL/HTML5) games in
the slashFM skateboarding studio. Choose Collection API on each. Configure
`GA_IOS_GAME_KEY`, `GA_IOS_SECRET_KEY`, `GA_WEB_GAME_KEY` and
`GA_WEB_SECRET_KEY` as Worker secrets. For initial deployment or rotation
use `cf deploy --secrets-file /private/path/keys.json` with a private JSON
object outside the checkout. Remove the temporary file after use. Later
code-only updates use `cf deploy`. Never put keys in the game, version control,
test fixtures, command arguments or screenshots. Keep subrequest traces off
because upstream collection URLs contain game keys.

On the deployed Worker, GET /v1/ios and GET /v1/webgl indicate whether the
corresponding keys are configured. To check delivery, opt in on a real build,
play one run and inspect Realtime in that platform's game. Use the GameAnalytics
sandbox for synthetic events. A POST returns HTTP 200 with
a JSON acknowledgement once the collector has accepted the batch. A GET never creates an event.

## Event contract

The client sends a random per-install player UUID, a session UUID and counter,
short build revision, major iOS or WebGL version and up to 24 events (4 KiB
total). The two identifiers are independent of leaderboard credentials. Each
event is an array of name, age in seconds and an optional integer value.
The relay converts ages to timestamps and reconstructs only permitted event
fields. It does not copy request headers to the collector. Cloudflare handles
connections and rate limits by IP. Treat geography from a relay as unreliable.
The endpoint is public. Counts are best-effort and can include retries, missed
events, test plays or fabricated submissions. Never use them to award scores.

- `user` starts a session and `session_end` reports duration in seconds.
- `Run:Start:<mode>`, `Run:Reset:<mode>` and `Run:Leave:<mode>` distinguish
  actual attempts, mid-run resets and exits.
- `Run:Finish:<mode>:<result>` and `Run:Retry:<mode>:<result>:Within10s`
  (or `Later`) let you compare immediate retries after a personal best with
  retries after a miss. The first positive record and beating a prior record
  have separate labels. No score is sent.
- `FirstTrick:<mode>` carries elapsed seconds to the first successful trick.
- `Tutorial:RollBrake`, `Tutorial:Ollie`, `Tutorial:Flip` and
  `Tutorial:Complete` identify milestones.
- `Board:<graphic>` identifies a saved deck graphic.

For a first read, use Explore with Design event **counts** for one mode,
build and date range. Divide Within10s retries after Best by finishes marked
Best, then repeat for Scored and Miss. Display the denominator and leave
empty groups blank. Use unique players for tutorial reach, and use the
retention view to compare the fraction who return on day 1 or 7. Results
describe consenting installations only. Reinstalling or re-enabling sharing
creates another identifier. Avoid combining the iOS and Web counts as people.
