# Changelog

What changed in each release, for someone deciding whether and how to upgrade a
self-hosted instance. Internals, refactors, and dependency bumps are not listed here —
see the commit history for those.

Newest first. `## Unreleased` collects entries as changes land; cutting a release
renames it to `## vX.Y.Z — YYYY-MM-DD` (see [docs/dev/development.md](docs/dev/development.md)
§ Versioning & Releases for the full procedure).

Each release section uses only the subheadings it needs:

- `### Added` / `### Changed` / `### Fixed` — user-visible behaviour, in plain language.
- `### Upgrading` — anything an upgrade requires, and whether the release can lose
  collection or inventory data (see [README.md](README.md) § Data preservation).

## Unreleased

### Added

- Adding to a deck now has a "New cards" mode (#173): the copies join your collection and the deck
  in one step, so a deck you just bought no longer has to be entered twice. "Cards I own", the
  default, still takes only copies you already own.

### Changed

- Set completion (#113) now has an official set size for most sets, including recent expansions
  such as Throne of Eldraine and Kaldheim: where Scryfall publishes no size, it comes from
  [MTGJSON](https://mtgjson.com), and a token set counts all its cards. Sets with no known size
  say so instead of showing `owned / —`.

### Fixed

- Lander tokens and Lander creatures were sorted as lands by `type = land`, `{type}`, and the
  `type` sort key, because their subtype contains the word "land". They now count as the
  artifact or creature they are. Copies already marked placed in a land location show up in the
  re-sort worklist.
- In a `{set_family}` location holding more than one set, such as a set and its tokens, section
  headers on the placement page now start with the set (#211). Before, the same header could
  appear once per set.

### Upgrading

- The catalog refresh now also downloads MTGJSON's set list (about 12 MB), so the server needs
  outbound access to `mtgjson.com` as well as Scryfall. If MTGJSON is unreachable, the refresh
  fails and the previous set data stays in place.
- The first boot after upgrading reloads the catalog (a few minutes); set completion shows no
  sizes until that finishes.

## v0.4.0 — 2026-11-12

### Added

- Decks (#122): a new Decks page creates, renames, and deletes decks and adds or removes their
  cards by set, number, finish, and language. A deck's cards are taken before any location rule,
  so they no longer show up in a binder or bulk — no need to delete them from the collection.
  Place cards files them into the deck box like any other location. If the collection owns fewer
  copies than a deck lists, the deck keeps its list and shows what's missing; removing cards from
  the collection refuses to cut into a deck's copies, and the restore preview warns when a file
  would leave a deck short. Deleting a deck sends its cards back to wherever the rules put them.
- Location audits (#108): Place cards links to a new Audit locations page that lists every
  location with when it was last audited. Auditing one lists what's recorded there; count what
  you actually find, and enter cards you find that aren't listed. Completing the audit takes
  the cards you didn't find off the location (they show up again under Place cards), records
  the found ones there, and asks which location a misfiled card came from when it's recorded
  elsewhere. Cards that aren't in the collection are only reported. Nothing changes until you
  complete, and a walk in progress survives a reload in the same browser. Backups carry every
  location's audit history (#183).

### Changed

- Exports are now `format_version` 3, which adds decks (their names and cards), placed copies
  recorded in a deck, and location audit history. Files exported by earlier releases
  (`format_version` 1) still import, but restoring one clears audit history: each audit checked
  a placed ledger the restore replaces, and the restore preview says so before you confirm. A
  release before this one can't read a version 3 file.

### Fixed

- Removing cards whose copies could have come from more than one place asks where each was taken
  from (a location, or unplaced), and only that location stops counting it as placed. Before, the
  first location alphabetically lost the copy, whichever one it really left. A restore from file
  still takes copies off in that order (#158).
- A restore lists which placed copies it will take off the ledger, and from which location or
  deck, both before you confirm and after it finishes, so you can check those places. Before,
  the preview gave no location, and it warned about nothing when the file had no placed ledger
  of its own, even though the restore then pruned the existing one (#181).
- Target sets typed in capitals or with spaces (`GRN`, ` grn `) are now tracked as `grn`, so
  they count owned cards instead of staying at 0. Either spelling unmarks the set. A restore
  file that lists the same set twice (in any spelling) reports the second entry and skips it
  (#175).
- A rule or the bulk location can no longer be saved with an empty name, and the restore preview
  reports one. Names are saved trimmed (#175).

### Upgrading

- The upgrade rewrites existing target sets to their lowercase, trimmed code. Spellings of the
  same set become one target. A target whose code was only spaces tracked nothing and is removed
  (#175).

## v0.3.0 — 2026-10-06

### Added

- Placement shows each row's section — the sort-key categories it falls under (e.g. `Color R ·
  Type Artifact · CMC 1–3`) — as a divider before the row, so a first-pass inventory gives the
  user something physical to go on even before any neighbouring card is placed.
- Placement rows get an "Up to here" button, marking everything from the top of the location
  through that row as placed in one action — the middle ground between ticking one card and
  marking a whole location. Undoable as a single batch, like "Mark all placed".
- New sort key `set_released_at` orders cards by the set's own release date rather than the
  card's, so a location sorted by `set_released_at,collector_number` gets sections labelled by
  set (e.g. "Set DOM") instead of by year, even for a set whose cards carry different card-level
  dates (Secret Lair drops, promos).
- Placement rows for a card that already has copies at that location now say so ("Add to the 3
  copies already here") instead of anchoring the hint on cascade neighbours, and a neighbour
  hint now names the printing (`Lightning Bolt (m10 146)`), not just the card, so it can't point
  at the wrong one of several printings in a row.

### Fixed

- Placement and Inventory now scroll the open location's header into view once its data has
  loaded, so a reload, Back/Forward, or a fresh `?location=` link reliably lands on it instead
  of sometimes staying near the top.
- The Remove cards panel only stages copies you own, capped at the owned quantity (counting
  what is already staged), and shows the owned quantity on each row; if the collection changed
  before you confirm, it marks the rows that no longer fit. The API now rejects a
  removal of copies the collection doesn't hold with a 400 instead of silently clamping it.

## v0.2.0 — 2026-09-26

### Added

- Inventory rules can negate `set_code`, `color_identity`, `type`, and `finish` clauses with
  `!=` (e.g. `finish != foil`).
- Inventory rules can match printed language (`language = de`, `language in (de, fr)`,
  `language != en`) and sort by it (`language`, English first then by code), so non-English
  copies can be routed to their own binder or box.
- Inventory rules can match a card's supertype (`supertype = basic`, `supertype in (basic,
  legendary)`, `supertype != basic`), so `type = land and supertype = basic` routes the 12 basic
  lands to their own box separately from every other land.
- Inventory rules can match token cards (`token = yes`, `token = no`, `token != yes`) by Scryfall's
  `layout`, so tokens can be routed to their own box or binder, or excluded from a rule, while
  staying in the collection — `type` and `supertype` still sort them by creature or artifact.
- Everything hand-made in the app — the collection, set targets, location rules, bulk spec,
  and placed ledger — can be exported to a versioned JSON file ("Back up & restore…" on the
  Collection page, `GET /api/export`, or Skir `ExportData`), fulfilling v0.2.0's data
  portability promise. An exported file imports into any release of the same major version
  or the next one; a release dropping an older format version says so under `### Upgrading`.
- The exported file can be read back in from the same Backup page (a preview shows, per
  section, how many entries will import and names any entry it can't, and warns if the
  ledger it carries would exceed the collection it carries before you confirm),
  `POST /api/import-data` (or `/api/import-data/preview` to check first), or Skir `ImportData` /
  `PreviewImport`. The collection always replaces in full; every other section replaces only
  when the file has it, and is left untouched otherwise. A placed copy the restored collection
  doesn't own enough of is pruned from the ledger right after import, the same as any other
  collection-shrinking write. The round trip is byte-for-byte exact, including every finish
  and the zhs/zht split.

### Changed

- The deckstats CSV importer, its "Import / reset collection…" page, and `POST /api/import` /
  Skir `ImportCollection` are removed — a collection-only import is a lossy, unverified path
  now that the own-format restore above covers it. Restore a collection from "Back up &
  restore…" instead.

### Fixed

- `type = land` and `{type}` place a double-faced or transform card by its front face only, not
  whichever face happens to say "land" (CR 712.8a). Existing modal-DFC and transform-to-land cards
  move out of the Land location the next time a projection runs.

### Upgrading

- **Refresh the catalog after upgrading, and let it finish.** `token` clauses read a catalog
  field that only a full reload fills in, and the first Refresh after the upgrade does that
  reload (a few minutes). Until it completes, `token = yes` and `token = no` match no card,
  and those cards fall through to later rules without an error. The Catalog page loses track
  of a running refresh if you reload or leave it; the reload is done once the page shows
  "Last refresh: succeeded" again.

## v0.1.0 — 2026-09-23

First tagged release. See [README.md](https://github.com/NicoVIII/tcg-card-collector/blob/v0.1.0/README.md) § What works today for what the
service does.

### Added

- Search the Catalog page by card name (case-insensitive substring) and set code.
- Search the Collection page the same way, and list the collection over REST
  (`GET /api/collection/cards`).
- Search the Inventory page's projection by card name and set code, to answer
  "where is card X" without opening every location.

### Changed

- The Inventory page's projection now collapses to a list of locations (name +
  card count); opening one shows its cards, paged and scrollable, instead of every
  location's full table rendering on one page.

### Upgrading

There is no earlier tagged release to upgrade from, but anyone running a `main` image
built before this tag needs to take the same steps, because two migrations already
merged to `main` (`0016_collection_copy_key.sql`, `0017_placed_cards_copy_key.sql`)
rebuild `collection` and `placed_cards` around finish and language:

- **Back up the database file first.** Both migrations do a `DROP TABLE` mid-rebuild;
  no data is lost by the migration itself, but there is no going back without a copy.
- **Every existing owned copy is backfilled as `nonfoil`/`en`.** The model has no
  "unknown" finish or language, so until re-imported, all owned copies read as English
  nonfoil — even ones that are actually foil or in another language.
- **Re-import the collection** (a deckstats export, now read with its `is_foil`/
  `language` columns) to recover the real finish/language split.
- **Re-tick placements for copies that turn out to be foil or another language.** A
  pre-migration tick is attributed to the `nonfoil`/`en` kind; once a re-import reveals
  the real finish/language, that copy shows as unplaced again under its new identity,
  while the old tick stays on the (now probably wrong) `nonfoil`/`en` entry.

From v0.1.0 on, an upgrade never loses collection or inventory data (see README §
Data preservation) — this is the one release where that promise does not yet hold.
