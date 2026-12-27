# Daily Spot rankings

A standalone Cloudflare Worker with one D1 database for slashFM skateboarding.
The game can play and keep local records without this service.

- `GET /v1/spots/{day}` returns the top ten, the winning DS01 replay and the
  caller's best and rank. Day is the Unix day in UTC. Anonymous reads work
  without authentication.
- `POST /v1/spots/{day}` accepts JSON `{score, replay}` for today only.
  Use a 64-character lowercase hex token as a Bearer credential on a write
  or a personal read. The game derives it per day from a random local key.
  Losing that key loses access to the old identity.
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
preflight from an itch.io origin after release.
