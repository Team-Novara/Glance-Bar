# Test Strategy

## Current baseline

`npm run test:vitest` currently verifies 58 test files and 919 tests. The count is a snapshot, not a release gate; the required gate is a clean command result.

## Test layers

- `src/state`: event bus, aggregation, resolver, and pure scheduling policy.
- `src/providers/core`: contract, adapter, registry, manager, lifecycle, and health summaries.
- `src/providers/impl`: mock and real-provider event/lifecycle behavior.
- `src/runtime`: Tauri parsing, system actions, scheduler service, window policy, and fallback behavior.
- `src/features/desktop`: templates, hooks, settings, and provider-status UI.
- `scripts/qa-showcase-interactions.mjs`: showcase interaction checks.

## Change requirements

- Provider, runtime, resolver, or scheduler changes require focused unit tests.
- Priority/order changes require scheduler coverage.
- UI template changes require accessible rendering coverage where meaningful.
- Native command changes require TypeScript boundary parsing/fallback coverage and Rust checks.

## Commands

```bash
npm run typecheck
npm run lint -- --max-warnings=0
npm run test:vitest
npm run qa
cargo check --manifest-path src-tauri/Cargo.toml
cargo clippy --manifest-path src-tauri/Cargo.toml -- -W clippy::all
```

The complete `npm run qa` command runs the Vitest suite, the Showcase interaction
journey, and the production build. The Showcase journey forces the
`i18nextLng` browser cache key to English and verifies that Tauri fixture events
are scoped to `/showcase`; navigating to `/desktop` must not inherit the fixture
payload.

## Linux download observation

On a Linux machine with the Tauri build dependencies, run the browser fixture from the repository root.

```sh
npm ci
npx playwright install chromium
node scripts/test-linux-downloads.mjs
```

Set `GLANCE_CHROMIUM` to an existing Chromium executable to use a system browser. The fixture builds the native reader with `linux-downloads-validation`, serves controlled transfers over loopback and isolates the browser profile, home and XDG configuration. It checks two concurrent transfers, an initial snapshot during a transfer, cancellation, a successful finish, a missing directory, recovery and disabled XDG settings. A non-root run also checks a directory with read permission removed.

The Linux observer scans regular `.crdownload` markers in the configured directory once per second. It ignores symlinks and directories, caps the count at 1,000, and reports a read error if it cannot finish within 10,000 entries. Removing a marker can mean success, cancellation or failure. Disappearance of the last marker produces `ended_unknown` with indeterminate progress. The IPC payload contains only status, count, progress, accuracy, controllability, diagnostic code and check time.

Chromium 156.0.8078.79 on Debian 13 exercised the native reader. A production frontend in a locally built Tauri app under X11/WebKit showed Resident, Downloading, 2 downloads, Downloading, Download ended and Resident. It also showed Download unavailable when the test directory was removed and recovered after recreation. Firefox and packaged desktop coverage are separate gates.
