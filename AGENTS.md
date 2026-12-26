# AGENTS.md

Self-hosted service for managing a Magic: The Gathering collection and planning its physical organization: Gleam backend (Erlang target), SolidJS/TypeScript frontend, connected by a Skir contract that generates code for both sides. Read [docs/vision.md](docs/vision.md) for goals and non-goals before judging whether a feature or design change is in scope.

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

What this repo adds to `code-style.md`; each sub-tree's AGENTS.md adds its own specifics.

- **Boundaries are settled; module internals are not yet.** Bounded-context and layer boundaries are lint-enforced and deliberate. Code inside modules largely hasn't had a manual review: where it conflicts with the standards, follow the standards, not local precedent. Don't refactor it on the side: add the finding to #141.
- **The third copy of a pattern extracts a shared function**; the first two may stay.
- **Expected failures on the wire** ([ADR 0021](docs/decisions/0021-expected-failures-are-explicit.md)): an outcome the client branches on is a typed response variant; a user-input error the client should have prevented is a 400 with a message (`PresentedError` `BadRequest`).
- **A new or tightened rule ships with its migration**, in the same change or in dedicated commits right after, one per rule or cohesive area. A migration too large for that gets an issue, and is not absorbed "when touched". Lint suppressions are for genuine exceptions with a reason, never for code that merely predates the rule.

## Skeleton First

Names and boundaries are reviewed before bodies exist, because they are cheap to fix in prose and expensive in a diff.

- **A new module, or a change to public types or signatures across more than one module**: first present the skeleton — module paths, types, function signatures, one line of purpose each — and wait for approval before writing bodies. Changes confined to one function's body skip this.
- **An approved or maintainer-written skeleton is fixed.** If a body turns out to need a different type, signature, or module split, stop and say why instead of changing it.

## Development

- Tasks run through `just` (`just --list`). `just check` has to pass before a commit, and `just skir-gen` regenerates code from the contract. Read [docs/dev/development.md](docs/dev/development.md) before setting up a clone, cutting a release, or changing the export format.
- A user-visible change adds its line to [`CHANGELOG.md`](CHANGELOG.md) under `## Unreleased` in the same commit.
- A commit subject's `(#N)` is the issue it serves, not a PR — Dependabot and external agents are the only PR traffic here.
- Check [docs/decisions/](docs/decisions/README.md) before questioning a settled design. A changed mind gets a superseding ADR.
- The skills in [.claude/skills/](.claude/skills/) encode this project's settled judgement, not generic best practices. Consult the one for the aspect you are designing or reviewing, unless an accepted ADR or the issue already settles the question — then cite that.

## Issues

- GitHub issues only — no Projects.
- Only `foundation` issues carry a scope label.
