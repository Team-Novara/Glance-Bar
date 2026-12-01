# Glance Bar Contributor Contract

Glance Bar is a Windows-first desktop status hub built with Tauri 2, Rust, React, TypeScript and Vite. Work from the active milestone and use the structure guide to choose where a change belongs. [Execution plan](docs/plans/GLANCE_BAR_PLAN.md) · [Structure and dependency guide](docs/plans/STRUCTURE_REFACTOR_PLAN.md)

The product path is `Provider → HubEventBus → aggregation → resolver/scheduler → /desktop`. Use `/showcase` for fixtures and visual QA. Keep production observations and capability reports grounded in the native source.

## Directory and dependency rules

```text
src/app                 -> composition only
src/features            -> entities, providers, runtime, state, shared
src/entities            -> domain types and configuration
src/providers           -> entities, runtime, shared, state
src/runtime             -> entities, shared, state
src/shared              -> shared and entities
src/state               -> entities and shared
src-tauri/src           -> native leaf modules
```

- Import domain types from `@/entities/status` or `@/entities/provider`, provider infrastructure from `@/providers/core`, and the Tauri boundary from `@/runtime/tauri`. Place data-source implementations under `src/providers/impl/`.
- Keep scheduling policy in `src/state/desktopStatusScheduler.ts`. The 250 ms timer and subscriptions belong to `src/runtime/scheduler/schedulerService.ts`.

## Provider contract

- Implement `HubProvider` for each data source and publish normalized events through `connectProviderToEventBus`. Aggregation and scheduling own card selection. [Provider SDK](docs/providers/PROVIDER_SDK.md)
- Make `start`, `stop` and the unsubscribe function returned by `subscribe` idempotent. Keep `status` synchronous and free of I/O.
- Report lifecycle and health separately. Declare capability kind, origin and support explicitly. Validate the native path, displayed state and fallback on the target platform before marking a capability available. [Platform capability matrix](docs/plans/PLATFORM_CAPABILITY_MATRIX.md)

## Runtime and privacy

- Route system observations and actions through native Tauri commands or events and a TypeScript runtime module. React templates call the runtime or a feature hook. Use `getTauriInvoke` to detect Tauri and return a safe fallback in the browser.
- Project native data to the bounded fields in its IPC contract before sending it to the frontend. Keep raw private payloads, process lists, paths, credentials and usernames out of IPC and diagnostics. [Architecture](docs/architecture/ARCHITECTURE.md)
- Put native handlers in `src-tauri/src/commands/` and platform-specific window and media code in the corresponding `window/` and `media/` modules.

## Verification

Run the checks relevant to the change. Provider, runtime, resolver and scheduler changes require focused Vitest coverage. Reuse `src/shared/test-util/fixtures.ts` for common observations. For card-selection changes, publish a representative event through the bus and assert the card displayed on `/desktop`.

```bash
npm run typecheck
npm run lint
npm run format:check
npm run test:vitest
```

For browser interactions, use the repository's Playwright journeys. `npm run qa` runs Vitest, showcase and desktop interactions, showcase screenshots and the production build. [Test strategy](docs/qa/TEST_STRATEGY.md)

```bash
cargo fmt --manifest-path src-tauri/Cargo.toml -- --check
cargo test --manifest-path src-tauri/Cargo.toml
cargo check --manifest-path src-tauri/Cargo.toml
cargo clippy --manifest-path src-tauri/Cargo.toml -- -W clippy::all
```

Before freezing a release candidate, run `node scripts/release-precheck.mjs` on a clean checkout and record its commit and result. The freeze procedure lists all 12 checks and the evidence needed for the candidate. [Candidate freeze procedure](docs/release/CANDIDATE_FREEZE.md)

When a macOS PR job ends before its first step, inspect the allocation annotation. Retrying failed jobs preserves the completed checks and moves the macOS Rust and public-media jobs to the macOS 26 Apple Silicon pool. Record the image that produced the result. A test failure on macOS 15 still needs verification on that image. [CI workflow](.github/workflows/ci.yml)

For Linux and macOS package changes, exercise the downloaded artifact on the target OS and record its commit and checksum. Distinguish checks run on a hosted desktop from the physical configurations still awaiting verification. Keep the standard Linux and opt-in MPRIS package results separate. [Native package checks](https://github.com/Team-Novara/Glance-Bar/blob/cf95fa3ed539cc331445c4fb074502df6be12992/docs/qa/UNIX_PACKAGE_VALIDATION.md)

## Resuming CXWorkflow development

Use the official CLI from a sibling checkout of `jay77721/CXWorkflow`. Run these commands from the primary Glance Bar checkout. Keep the same `GLANCE_ROOT` when working in a linked worktree. [Upstream CLI and role definitions](https://github.com/jay77721/CXWorkflow)

```sh
GLANCE_ROOT="$(git rev-parse --show-toplevel)"
CXWF_CLI="$(cd ../CXWorkflow && pwd)/scripts/cxwf.py"
test -d "$GLANCE_ROOT/.cxworkflow" || python3 "$CXWF_CLI" --root "$GLANCE_ROOT" init
python3 "$CXWF_CLI" --root "$GLANCE_ROOT" status
python3 "$CXWF_CLI" --root "$GLANCE_ROOT" check --json
```

On an existing checkout, read the latest Secretary brief in `.cxworkflow/briefs/`. On a fresh checkout, recover the active task IDs from the delivery queue. Match each in-flight item to its branch, PR, tested commit and latest CI run. Recreate missing tasks with `task add --id ID --title TITLE --owner ROLE` and record the verified handoff before assigning more work. The plan and GitHub links survive loss of the local state. [Delivery queue](docs/plans/GLANCE_BAR_PLAN.md#cross-platform-delivery-queue) · [Open PRs](https://github.com/Team-Novara/Glance-Bar/pulls)

- **Commander** chooses the next small change and its acceptance check. **Secretary** records assignments, state transitions and exceptions in the shared store. Before starting a manual or scheduled run, check the Secretary's active owner and the matching GitHub PR and workflow run. Rejoin existing work or choose an independent queue item while another target is occupied or awaiting hardware.
- **Developer** owns implementation on the task branch, commits in small steps and hands the commit and reproduction steps to Secretary as `ReadyForTest`. A separate **Tester** exercises the normal product entry point, records the build, platform and result, and moves the task to `Fixing` or `Accepted`. Return fixes to the Tester before merging under the protected-branch policy.
- **Reporter** updates the English plan at milestones with merged PRs, exact tested revisions and remaining evidence, then reports the accepted task to Secretary. **Observer (watchdog)** flags stalled ownership, duplicate runs and rate-limit pressure to Secretary at exceptions. Commander resolves them and adjusts concurrency. Sustained multi-module work can use CXWorkflow level 3 to staff all six roles.

## Documentation and Git

- Update current docs in the same change as the behavior, contract, structure or quality gate they describe. Treat `docs/archive/` as read-only historical evidence.
- Work on a focused branch and submit changes to protected `main` through a PR. Push only when requested. [Contribution guide](CONTRIBUTING.md)
