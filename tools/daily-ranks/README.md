# Daily Spot rankings

A standalone Cloudflare Worker with one D1 database for slashFM skateboarding.
The game can play and keep local records without this service.

- `GET /privacy` serves the in-game privacy policy as a standalone page.
  It accepts no user input and makes no request to the database.
- `GET /v1/spots/{day}` returns the top ten, the winning DS01 replay when
  available and the caller's best and rank. Day is the Unix day in UTC.
  Anonymous reads work without authentication. Add `?replay=DS02` on any
  board request to also receive carving runs. Both formats use the same
  frame layout and bounds. A client without this capability gets the same
  rankings with `replayAvailable: false` when the leader used DS02.
- `POST /v1/spots/{day}` accepts JSON `{score, replay}` for today only.
  Use a 64-character lowercase hex token as a Bearer credential on a write
  or a personal read. The game derives it per day from a random local key.
  Losing that key loses access to the old identity.
- `DELETE /v1/spots/{day}` accepts the same day's Bearer credential and an
  empty body for any of the 90 readable dates. A single D1 batch removes
  that player's result and any winning replay they own for the date, then
  returns the updated board. Repeating the request is safe. DELETE shares
  the POST rate limit. Local records and gear are independent.
- Every successful board response includes `canRemove: true` and a boolean
  `replayAvailable`. After a withdrawal the caller has no public entry
  (`rank: 0`, `score: 0`, `name: ""`). When no winning tape exists the
  response contains `replayAvailable: false` and `replay: ""`.
- A D1 batch keeps only each player's best score per day. Ties sort by time
  reached, then player digest. Only the top replay for that day is stored.
  The database contains day, daily player digest, score, time and the top
  inputs. Public names are generated from daily digests.
- Today and the previous 89 days are readable. A daily job deletes older
  rows at 00:17 UTC. Edge rate limits use the connecting IP per location.
  The application doesn't log addresses, credentials or replay bodies.
- Scores are client-reported. Input bounds and headers are validated and
  playback checks the bank in PlayerSim. The server doesn't simulate a run
  or rule out fabricated scores, duplicate identities or copied inputs.

## When the leader withdraws

The next skater takes first place. The service never kept their replay.
A submission from today's new leader at their exact best can restore the
replay without changing their original time. A new winning run also
supplies a replay. On a closed date the ranking stays available without a
replay until expiration.

Ship clients that recognize `replayAvailable: false` before turning on
withdrawals. Builds 44 and 45 show rankings as unavailable for a date with
scores and no winning replay. New clients should hide the removal action
when the server omits `canRemove`. This update needs no database migration.

## Validation and deployment

From this directory, run `npm ci` then `npm test`. Tests run the built Worker
against ephemeral local D1. Never submit test scores to the public service.

Use the project's cf version. On the signed-in release account, confirm the
database named `slashfm-daily-ranks` before applying new migrations.

```sh
export PATH="$PWD/node_modules/.bin:$PATH"
cf d1 list
cf d1 migrations apply "$DATABASE_UUID" --dry-run
cf d1 migrations apply "$DATABASE_UUID"
cf deploy --dry-run
cf deploy
```

The fixed workers.dev endpoint in `scripts/daily_ranks.gd` must match the
deployed hostname. Check GET and the Authorization/Content-Type OPTIONS
preflight for POST and DELETE from an itch.io origin after release. Keep
all test writes and removals in local D1.
