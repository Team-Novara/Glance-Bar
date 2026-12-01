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

## Linux window policy

Build the frontend and opt in to the native X11 window policy, then run the overlay check. The Linux window policy workflow lists the Ubuntu dependencies for Openbox and Sway.

```bash
npm ci
npm run build
cargo build --locked --manifest-path src-tauri/Cargo.toml --features linux-x11-window-validation,tauri/custom-protocol
scripts/test-linux-x11-window.sh src-tauri/target/debug/app
scripts/test-linux-wayland-window.sh src-tauri/target/debug/app
```

The Openbox check starts a private Xvfb display, Openbox, the real Glance Bar webview, and a second GTK window. It opens Settings through the bar's native menu, activates the real preference controls, and reads both EWMH state and client stacking order. Active fullscreen, exit, and the disabled avoidance setting are checked separately. The Sway check runs a private compositor with an XWayland Xfce StatusNotifier host. It identifies each Glance Bar surface through the compositor, closes it, activates its exported tray actions and checks the original process’s WebKit accessibility tree. It also verifies that a second Wayland window can keep focus in fullscreen.

On December 1, 2026, the archived Ubuntu opt-in package (`27e157a6d5650dd11194140e0fb2382d18c0b120d63b792c2d57b9f35df3eba2`) reproduced the old enabled controls on both transports. In the corrected build, pointer clicks on Xfce 4.20.4’s native Wayland panel restored Resident and Settings on both Sway 1.10.1 surfaces. The native xdg-shell client had no XID. The XWayland 24.1.6 client retained its XID across recall, while Sway omitted ABOVE and BELOW from its supported properties. Both Settings switches remained disabled and unchecked on these surfaces. Physical compositor sessions, multiple monitors and fractional scaling remain open. [Archived Ubuntu package](https://github.com/Team-Novara/Glance-Bar/actions/runs/46697184972/artifacts/15515395417)
