# AGENTS.md

## Project Scope

Self-hosted service for managing a Magic: The Gathering collection and planning its physical organization (catalog sync, collection import, location rules → projections). The MVP vertical slice is complete end-to-end. See [docs/vision.md](docs/vision.md) for goals, direction, and non-goals before judging whether a feature or design change is in scope.

## Stack

Gleam backend (Erlang target) + SolidJS/TypeScript frontend, connected by a Skir contract (contract-first RPC with code generation for both sides).

## Standards

The standards this repo is held to are a git submodule at `docs/standards/`. If the folder is empty, run `git submodule update --init`.

- **A task usually falls under several standards. Read every one whose work it includes before starting.**
- **Where the repo falls short of a standard and has not declared that as deliberate, what a change adds follows the standard as far as it can on its own.** Where that would take structure the repo lacks, or moving existing code, follow the repo and name the gap in the answer. Don't widen the task to close it.

Each standard, with the work it is read before:

- `docs/standards/architecture.md` — designing, changing, or reviewing module structure, domain types, boundaries, or error handling.
- `docs/standards/code-style.md` — writing or reviewing any code.
- `docs/standards/language-choice.md` — starting a new script or tool, or adding a language.
- `docs/standards/testing.md` — writing, placing, or reviewing tests, or verifying by hand that a change works.
- `docs/standards/commit-messages.md` — writing a commit message.
- `docs/standards/repo-setup.md` — changing the repo's tooling: task runner, hooks, CI, devcontainer, dependency updates, releases, security settings.
- `docs/standards/documentation.md` — deciding where knowledge gets written down, or writing or reviewing a README, CONTRIBUTING.md, AGENTS.md, changelog entry, decision record, or developer doc.
- `docs/standards/github.md` — filing, refining, labelling, or closing an issue, grooming the backlog, or scoping a milestone.
- `docs/standards/server-backend.md` — designing, changing, or reviewing the backend: its contexts, use cases, API contract, database schema, or migrations.

## Code Shape

Readability rules that hold across the stack; each sub-tree's AGENTS.md adds its own specifics.

**Boundaries are settled; module internals are not yet.** Bounded-context and layer boundaries are lint-enforced and deliberate. Code inside modules largely hasn't had a manual review yet. Where it conflicts with the rules below, follow the rules, not local precedent. Don't refactor unreviewed internals on the side: add the finding to #141, where they're worked off in one deliberate pass.

- **Top-down order**: every definition references only things defined above it — types, then helpers, then the functions that use them, with the entry point (`register`, `main`, the page component) last. Circular references are the only exception.
- **Small, single-purpose functions** are the unit of decomposition. A `// this block does X` comment is the trigger to extract `x()`; skip extraction only when it would thread many parameters or add pure indirection.
- **Comments say why, never what.** If types and names already say it, cut it. Prose is warranted for doc comments on public APIs, type-lossy seams the signature can't express, and short orientation labels in long functions.
- **Repetition is a helper waiting to be named**: the third copy of a pattern extracts a shared function; the first two may stay.
- **Expected failures are explicit** ([ADR 0021](docs/decisions/0021-expected-failures-are-explicit.md)): a `Result` error variant in code, never a clamp or no-op that hides it. On the wire, a domain outcome the client branches on is a typed response variant; a user-input error the client should have prevented is a 400 with a message (`PresentedError` `BadRequest`). The client prevents the request or handles the rejection actionably.
- **A new or tightened rule ships with its migration.** Existing code is brought up to it in the same change, or in dedicated refactoring commits right after — one per rule or cohesive area, each passing `just check` and explaining the rule it applies. A migration too large for that gets an issue and is worked off deliberately, not absorbed "when touched". Lint suppressions are for genuine exceptions with a reason, never for code that merely predates the rule.

## Skeleton First

Names and boundaries are reviewed before bodies exist, because they are cheap to fix in prose and expensive in a diff.

- **A new module, or a change to public types or signatures across more than one module**: first present the skeleton — module paths, types, function signatures, one line of purpose each — and wait for approval before writing bodies. Changes confined to one function's body skip this.
- **An approved or maintainer-written skeleton is fixed.** If a body turns out to need a different type, signature, or module split, stop and say why instead of changing it.

## Development

Task runner is `just` with `::` module scoping (`just --list` for everything). The most-used commands: `just dev` (run backend + frontend), `just check` (all checks), `just skir-gen` (regenerate from contract).

A commit subject's `(#N)` is the issue it serves, not a PR — Dependabot and external agents are the only PR traffic here.

Environment setup for a fresh clone (dbmate, lefthook), repository layout, and the full quality-gate reference live in [docs/dev/development.md](docs/dev/development.md).

A user-visible change adds its line to [`CHANGELOG.md`](CHANGELOG.md)'s `## Unreleased` section in the same commit — internals, refactors, and dependency bumps don't. See [docs/dev/development.md](docs/dev/development.md) § Versioning & Releases for the release procedure.

Architecture decisions with real alternatives are recorded as ADRs in [docs/decisions/](docs/decisions/README.md). Check there before relitigating a settled design; a changed mind gets a superseding ADR, and a new decision of that weight gets a new record.

Opinionated dual-mode (design-consult + review) aspect skills live in [.claude/skills/](.claude/skills/): `architecture`, `domain-design`, `contract-design`, `data-migrations`, `documentation`, `qa`, and `ux-design`. They encode this project's settled judgement, not generic best practices; consult the relevant one before designing or reviewing in its aspect. Skip the consult where an accepted ADR or the issue itself already settles the question in that aspect — cite it instead.

## Issues

GitHub issues only — no Projects. The scope document is [docs/vision.md](docs/vision.md).

- **Milestones are release scope, nothing else**: one per numbered version (`v0.1.0`), holding the issues that release is blocked on. Its description states what the version promises; an issue belongs in it only if the release would break that promise without it.

- **Exactly one type label**: `bug` (observed wrong behaviour), `foundation` (enabler work — DX, code quality, de-risking other work), `enhancement` (new capability), or `question` (a decision to make, nothing to implement yet).
- **Only `foundation` issues carry a scope label, exactly one**: `tooling`, `documentation`, `code-quality`, `testing`, or `security`.
