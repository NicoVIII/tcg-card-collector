# tcg-card-collector

[![Latest release](https://img.shields.io/github/v/release/NicoVIII/tcg-card-collector?style=flat-square)](https://github.com/NicoVIII/tcg-card-collector/releases/latest)
[![Release date](https://img.shields.io/github/release-date/NicoVIII/tcg-card-collector?style=flat-square)](https://github.com/NicoVIII/tcg-card-collector/releases/latest)
[![AI: X](https://img.shields.io/badge/AI-X-grey?style=flat-square)](https://github.com/NicoVIII/.github/blob/main/AI_POLICY.md#how-i-work)

A self-hosted service for managing a Magic: The Gathering card collection and planning its physical organization. Card metadata is synced from Scryfall, the owned collection is entered by hand and can move between installs as an export file, and user-defined location rules turn the collection into grouped and sorted projections — a plan for sorting real cards into real storage.

See [docs/vision.md](docs/vision.md) for why the project exists, where it is heading, and what it deliberately will not do.

## What works today

- Catalog sync from Scryfall
- Adding, removing, or adjusting owned quantities, correcting the placed ledger to match
- Location rules and inventory projections for physical sorting
- Place cards: file the projection into real storage one session at a time, with each row showing which section of its location it belongs in and an "Up to here" button to mark a run of cards placed at once
- Set targets: mark sets to collect and see how many of each set's cards you own against its official size (from Scryfall, or [MTGJSON](https://mtgjson.com) where Scryfall has none)
- Decks: a named list of owned copies kept out of the binders — the projection takes a deck's cards before any rule, shows what a deck is missing when the collection owns fewer than it lists, and won't let a removal quietly eat into a deck. Cards you haven't logged yet can join the collection and the deck in one step
- A re-sort worklist flags placed copies a rule change left behind, and re-points a renamed location's records without treating it as a physical move
- Location audits check a binder, box, or deck against what's recorded there and correct the record, including moving a misfiled card from where it was recorded
- The collection can be exported to a versioned JSON file and restored from one, byte-for-byte round-trip
- All of it available over Skir RPC and REST

## Status

The MVP vertical slice works end-to-end. Docker images are published to [GHCR](https://ghcr.io/nicoviii/tcg-card-collector) on every push to `main` and on `v*` version tags. The deployment model is a single user on a trusted network: the app has **no authentication — do not expose it to untrusted networks**.

## Self-hosting

```
docker run -d -p 8080:8080 -v tcg-data:/data ghcr.io/nicoviii/tcg-card-collector:0.4
```

- SQLite database is stored at `/data/tcg-card-collector.db` (override with `TCG_DB_FILE`)
- Migrations run automatically at container start
- Bind mounts must be writable by the container user (`webapp`, uid 1000)
- **No authentication — do not expose to untrusted networks**
- The running version shows in the page footer, and at `curl http://localhost:8080/api/version`

### Image tags

| Tag       | Tracks                                     |
|-----------|---------------------------------------------|
| `X.Y.Z`   | One exact release. Never moves.              |
| `X.Y`     | Patch fixes for that minor version (the example above). |
| `latest`  | The newest release. Moves across minor and major versions, including breaking changes. |
| `main`    | Every push to `main`. Unreleased, no data-preservation promise. |

Pin `X.Y` or `X.Y.Z` for a self-hosted instance; don't run `latest` unattended.

### Upgrading

Check [CHANGELOG.md](CHANGELOG.md) for the target version's notes before upgrading — what changed and any action the upgrade needs.

1. [Back up](#backup--restore) the database.
2. `docker pull` the new tag.
3. Recreate the container (`docker stop` + `docker rm` the old one, `docker run` with the new tag and the same volume). Migrations run automatically on start.

There is no supported downgrade: the `down` side of a migration is a development tool and does not restore data it dropped. Going back to an older version means restoring the backup and running the old tag.

### Backup & restore

The database is a single SQLite file; no other tooling is required.

**Backup while stopped** (simplest):

```sh
docker stop <container>
docker cp <container>:/data/tcg-card-collector.db ./backup.db
docker start <container>
```

**Backup without downtime**, using the `sqlite3` CLI bundled in the image:

```sh
docker exec <container> sqlite3 /data/tcg-card-collector.db ".backup '/data/backup.db'"
docker cp <container>:/data/backup.db ./backup.db
```

**Restore**: stop the container, copy the backup file into the volume as `tcg-card-collector.db` (remove any leftover `-wal`/`-shm` files alongside it), then start the container.

### Data export & import

Unlike the database backup above, exporting downloads a single JSON file with everything hand-made in the app — the collection, set targets, location rules, bulk spec, decks, placed ledger, and location audit history — that this app can read back in. Useful for moving a collection (and how it's organized) between installs, not just for disaster recovery. From the Collection page, "Back up & restore…" → Export collection; or fetch it directly with `curl http://localhost:8080/api/export -o export.json`.

The file's shape is fixed by a `format_version` and documented in [docs/portability/export.schema.json](docs/portability/export.schema.json) — point a JSON-aware editor at it to catch a hand-edit mistake as you type. A file imports into any release of the same major version or the next one; a release dropping an older format says so in its [release notes](CHANGELOG.md).

The same page's "Restore from file" reads that file back in — a preview shows, per section, how many entries will import and names any entry it can't (a bad set code, an unrecognized finish or language, an invalid rule expression), lists every placed copy the restore will take off the ledger because the restored collection owns fewer (and from which location or deck — shown again once the restore finishes, so you can check those places), or warns if a deck lists cards that collection doesn't own enough of (the deck keeps its list and shows what's missing). **The collection always replaces in full**; every other section replaces only when the file has it — a section the file doesn't have (an older export, or one written by an older build) is left untouched rather than cleared. The one exception is audit history: a file that restores the placed ledger without it (any export before `format_version` 3) clears it, because each audit checked a ledger that's gone, and the preview warns first. The round trip is exact: every finish and language the app tracks survives. Scripted restores can `POST` the file's raw content to `/api/import-data` (or `/api/import-data/preview` to check it first without changing anything) — for example `curl --data-binary @export.json http://localhost:8080/api/import-data`.

### Data preservation

From v0.1.0 on, an upgrade never loses collection or inventory data. A release that can't guarantee this says so explicitly in its [release notes](CHANGELOG.md).

The Scryfall catalog is external data and isn't covered by this promise — a migration may drop it, provided a re-sync restores it.

## Architecture

Gleam backend (Erlang target) and SolidJS/TypeScript frontend, connected by a [Skir](https://github.com/gepheum/skir) contract — contract-first RPC with code generation for both sides. The backend follows hexagonal architecture with DDD bounded contexts, and the boundaries are lint-enforced. This rigor is deliberate: the project doubles as an architecture playground, not just a tool.

## Development

Pull requests are welcome; for anything beyond a small fix, open an issue first so scope can be checked against the [vision](docs/vision.md). Setup, commands, and quality gates are documented in the [development guide](docs/dev/development.md).
