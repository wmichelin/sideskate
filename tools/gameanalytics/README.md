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

## Launch choice

The first launch after this update asks players with no saved choice, including
existing installations. Build 59 only stored positive consent. A stored refusal
also skips the question. The
game remembers that it showed the question even if the player closes the app.
Existing sharers skip the question and keep their ID. Turning off later does
not bring the question back.

The local `.prompt` record holds only `{"seen":true}`. It never grants
permission. If the game cannot save it, launch continues without prompting.
A player can still open **Settings → Play stats**. Choose **Sure!** at launch
or **Share stats** in Settings to opt in. **No thanks**, Back and Escape
continue without creating an ID or sending a request.

At launch a positive answer saves the notice version, time and installation
ID before any upload, even offline. The normal session queue handles retries.
Settings still checks service availability before enrolling. Turning off
clears queued events and removes the ID. The question stays dismissed.

### Release privacy checks

Keep the [in-game policy](https://slashfm-daily-ranks.slashfm-skating.workers.dev/privacy)
and the App Store privacy URL in sync. Review the
[Apple privacy rules](https://developer.apple.com/app-store/review/guidelines/#privacy),
[tracking definition](https://developer.apple.com/support/user-privacy-and-data-use/)
and [GameAnalytics developer policy](https://www.gameanalytics.com/trust/developer-policy)
when changing the data collected. Verify the signed app has no tracking prompt,
ad identifier access or tracking declarations. Confirm the app privacy answers
cover the actual identifiers, usage data and analytics purposes before App Store submission.

The developer assessed slashFM skateboarding as general audience with children
unlikely to play in December 2026. Reassess if the audience or marketing changes.
Section 4 of the GameAnalytics policy covers notice and safeguards when children
are likely to access a game.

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
  have separate labels. No score is sent. A retry is the next actual run on
  the same challenge, including reload time. Changing parks, returning home
  or ending the session breaks the sequence. Duel turns never count as retries.
  Replaying a recording generates no attempts.
- `FirstTrick:<mode>` carries elapsed seconds from starting play to the first
  successful bank of the session, including time spent retrying. Its mode is
  where the trick landed. Quick Lines needs a scoring line past the curb.
- `Tutorial:RollBrake`, `Tutorial:Ollie`, `Tutorial:Flip` and
  `Tutorial:Complete` identify milestones.
- `Board:<graphic>` identifies a saved change of deck graphic. Browsing and
  saving an unchanged deck are excluded.

### Reading a run

| Result | Meaning |
| --- | --- |
| First | First positive score on this challenge |
| Best | Beat the prior personal best |
| Beat | Beat the chosen rival, which also improves the personal best |
| Tie | Tied the prior personal best |
| Scored | Positive result below the record, or a scoring Duel turn |
| Miss | No score or matches banked |
| Clear | Completed the tutorial or banked a Quick Lines attempt in Line mode |

A Daily Spot attempt uses DailySpot for today, DailyPractice for an older
date, or DailyRival when chasing another player's mark on either date.
A retry counts against the previous attempt's mode and result even when the
next target changes. No rival names, IDs, dates or target values are sent.
For Trick Match, compare the number of calls cleared. A Quick Lines score
uses the same record as the results screen, including Neon Split’s separate
Street and Both Rails records. No run is inferred from tapping a button
without starting the attempt.

### Which challenges invite another run?

For a first read, use Explore with Design event **counts** for one mode,
build and date range. Divide Within10s retries after Best by finishes marked
Best, then repeat for Scored and Miss. Display the denominator and leave
empty groups blank. Use unique players for tutorial reach, and use the
retention view to compare the fraction who return on day 1 or 7. Results
describe consenting installations only. Reinstalling or re-enabling sharing
creates another identifier. Avoid combining the iOS and Web counts as people.


Compare DailySpot Best with DailyRival Beat. For each group, chart the
share that retry within ten seconds and the count of starts per session.
A small number of competitive players can produce many attempts. Check
unique players alongside event counts. A higher retry rate after a miss can
also mean frustration. Check whether the same cohort returns the next day
and where the tutorial loses players before changing the difficulty.

### Handling a player request

Use the player's private stats ID and platform to select the correct game.
Follow the [developer policy](https://www.gameanalytics.com/trust/developer-policy)
and [player request instructions](https://www.gameanalytics.com/trust/privacy-faq).
Do not request a Daily Spot player key. Turning off deletes the local ID
and queue, and starts no further transmissions. It cannot recall an in-flight
request or erase previously delivered data from GameAnalytics.
