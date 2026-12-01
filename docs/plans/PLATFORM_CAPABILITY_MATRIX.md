# Platform Capability Matrix

> Consolidated capability-by-platform status, compiled from the tree at
> `docs/platform-capability-matrix` HEAD `f083a72` (PR #74), 2026-10-25.
> Documentation only — it records what the code and docs already state; it
> records no new validation evidence and makes no new capability claims.

**Coverage: 33 rows = 11 capabilities × 3 platforms.** The capabilities are
the full platform-relevant surface of the tree: the 9 real provider kinds
(`src/providers/core/providerManager.ts:75-83` — clipboard, download, focus,
git, media, npm, system, docker, update; developer states grouped as one
capability) plus the native shell surfaces (window policy, tray, preferences,
autostart). Gate-style consts in the tree: **exactly 4** (see the Gate const
index below; verified by exhaustive grep this compilation).

Related: [STAGE6_CROSS_PLATFORM_DESIGN.md](STAGE6_CROSS_PLATFORM_DESIGN.md),
[LINUX_FOCUS_FEASIBILITY.md](LINUX_FOCUS_FEASIBILITY.md),
[MACOS_FOCUS_FEASIBILITY.md](MACOS_FOCUS_FEASIBILITY.md),
[KNOWN_LIMITATIONS.md](../release/KNOWN_LIMITATIONS.md),
[WINDOWS_SHELL_VERIFICATION.md](../qa/WINDOWS_SHELL_VERIFICATION.md),
[PACKAGING_REHEARSAL.md](../qa/PACKAGING_REHEARSAL.md),
[GLANCE_BAR_PLAN.md](GLANCE_BAR_PLAN.md) (PR numbers).

## How to read this matrix

- **These are capability states, not claims.** A row says what the code
  implements and what evidence exists — it never says "this works on that
  platform". "Compile-time support is not feature parity; no macOS/Linux
  capability claims are made" ([KNOWN_LIMITATIONS.md](../release/KNOWN_LIMITATIONS.md) §4).
- **State vocabulary** (capability states used in the table):
  - **real (Windows-verified)** — implemented, with recorded Windows
    verification evidence; the Windows MVP evidence gaps that remain are
    named in the evidence column.
  - **real — automated coverage only** — implemented in code with automated
    test coverage, but not yet demonstrated on physical Windows hardware, a
    packaged build, or real testers ([KNOWN_LIMITATIONS.md](../release/KNOWN_LIMITATIONS.md)
    "pending evidence" definition).
  - **real (shared code path) — unverified on platform** — the capability
    ships as platform-agnostic code with no platform gate; it compiles for
    the target (CI runs Rust checks on all three OSes, KNOWN_LIMITATIONS
    §1.2/§4) but has no recorded runtime evidence on that platform.
  - **gated behind `*_VALIDATED = false`** — a complete implementation
    exists, but a module-level gate const keeps the capability reporting its
    bounded `unsupported`/stub payload exactly as before. Per the STAGE6
    rule "validate on real target hardware before changing a capability
    from unsupported to available" (STAGE6_CROSS_PLATFORM_DESIGN.md:18),
    the gate flips only together with recorded real-hardware evidence and
    the updated gate test.
  - **stub — unavailable by design** — an explicit bounded
    `unsupported`/no-op stub; no implementation, no gate. Includes the
    "honest not-implemented" family (`system.rs:222-246`) and the developer
    states with no native contract.
  - **unsupported with research** — the stub is the honest terminal state
    per a recorded feasibility verdict; reopen conditions are documented.
- **Scope notes.** `get_notification_summary` is derived from the focus read
  on every platform (`commands/focus.rs:101-123`), so it lives inside the
  focus rows. `get_app_runtime_metadata` (bounded app version / platform /
  runtime facts, `commands/diagnostics.rs:16-22`) has no platform dimension
  and no capability claim, so it is not a row. `pause/resume/cancel_download`
  belong to the downloads rows.
- **Evidence discipline.** Every citation is a tree fact: `file:line` for
  code, a docs section for recorded evidence, and a PR number from
  [GLANCE_BAR_PLAN.md](GLANCE_BAR_PLAN.md) or the git log. Where the tree
  records no PR for a piece of baseline code, that is stated rather than
  invented. Gates verified during this compilation: `cargo test
  --manifest-path src-tauri/Cargo.toml` — 97 passed / 0 failed on this
  worktree (WSL Ubuntu, Linux target), and the four gate-off contract tests
  re-run by name filter (`cargo test --manifest-path src-tauri/Cargo.toml
  gate`): `media::linux`, `media::macos`, `commands::focus::linux`, and
  `window::linux` all ok — 4 passed / 0 failed, 93 filtered.

## The matrix

| Capability | Platform | Implementation state | Gate const | Validation evidence so far | What flips it live | Citation (file / PR) |
|---|---|---|---|---|---|---|
| Media (session observation + control) | Windows | real — automated coverage only | none (Windows-first path) | AUTOMATED PASS-class coverage: Rust pipeline tests + frontend provider tests (CI green matrix incl. `cargo test` since PR #41); KNOWN_LIMITATIONS §3.4: required two-player Windows walkthrough (session replacement, timeline edge cases, per-control verification — plan Days 8-9) not run | Record the Days 8-9 Windows hardware walkthrough (KNOWN_LIMITATIONS §3.4); no code gate to flip | `src-tauri/src/media/windows.rs` (GSMTC read); `src-tauri/src/commands/media.rs:17-44` (command), `:66-87` (control), `:100-154` (actions); MTA event thread `src-tauri/src/media/mod.rs:64-157`; plan baseline "Windows GSMTC path exists" (2026-09-05 plan §2) — no PR recorded for native baseline; evidence pending per KNOWN_LIMITATIONS §3.4 |
| Media | macOS | gated behind `MACOS_MEDIA_VALIDATED = false` | `MACOS_MEDIA_VALIDATED` (`src-tauri/src/media/macos.rs:62`) | Gate-off contract test passes (ran this compilation: `media::macos::tests::gate_keeps_the_capability_unsupported_by_default` ok); 13 pure-mapping unit tests run on Linux CI (PR #54); objc2 path never compiled locally — first real compile was PR #54's CI macOS job (STAGE6 macOS checkpoint) | Real-Mac validation (does `MPNowPlayingInfoCenter.defaultCenter` aggregate other apps' sessions for an observer process?), then flip const + update gate test in same change; event path (`start_media_monitor` is Windows-only, `monitoring/mod.rs:108-110`) belongs to the same step | `src-tauri/src/media/macos.rs:62,101-115` (gate), `:9-23` (source choice); gate test `:413-433`; STAGE6 "macOS media implementation checkpoint — 2026-10-24" incl. remaining validation work; PRs #54, #56, #48 |
| Media | Linux | gated behind `MPRIS_VALIDATED = false` | `MPRIS_VALIDATED` (`src-tauri/src/media/linux.rs:28`) | Gate-off contract test passes (ran this compilation); pure-logic unit tests verified on Linux: `cargo test` 40/40 at PR #45, 97/97 at HEAD (STAGE6 Linux media checkpoint; re-run for this matrix); WSLg-era: no real-desktop validation yet | Real-Linux-desktop validation per STAGE6 checklist (multi-player selection, connection rebuild, hung-player ~1s timeout bound, metadata across Firefox/VLC/mpv), then flip const + update gate test (`media/linux.rs:633-652`); event path still Windows-only (`monitoring/mod.rs:108-110`) | `src-tauri/src/media/linux.rs:28,60-72` (gate), `:633-652` (gate test); STAGE6 "Linux media (MPRIS) implementation checkpoint — 2026-10-24" (remaining validation :79-87); PR #45 |
| Focus (quiet-mode observation; control; derived notification summary) | Windows | real — automated coverage only | none (Windows-first path) | AUTOMATED coverage (frontend parser/provider/aggregation tests; plan Focus implementation checkpoint 2026-09-05); KNOWN_LIMITATIONS §3.3: exact Focus Assist fact read per Windows version + OS-version limitations are documented intentions without hardware evidence; Stop action renders only while active AND controllable | Record the Days 10-11 Windows hardware matrix (activation/completion, malformed payloads, Stop-action audit — plan Days 10-11; KNOWN_LIMITATIONS §3.3); no code gate | `src-tauri/src/commands/focus.rs:14-56` (HKCU QuietHours read), `:80-94` (control write), `:131-134` (`stop_focus_session`), `:102-123` (summary derived from focus read); 2s monitor `src-tauri/src/monitoring/mod.rs:25,59-94` (spawned `lib.rs:350`); plan baseline "Windows Focus Assist path exists" — no PR recorded for native baseline; KNOWN_LIMITATIONS §3.3 |
| Focus | macOS | unsupported with research (stub is the honest terminal state) | none — no gate named by design (verdict says the gate precondition is unmet) | Feasibility verdict recorded (PR #73): the only documented API (`INFocusStatusCenter`, macOS 12+) reports an app-relative, sharing/allow-list-dependent `isFocused` that cannot honestly fill `active`; FamilyControls exposes no focus state and is approval-gated; `~/Library/DoNotDisturb/DB/` files are undocumented, sandbox-unreachable, blind to cross-device/scheduled modes. Code is the bounded stub: `code: "unsupported"`, `controllable: false` | Reopen conditions (MACOS_FOCUS_FEASIBILITY "What would reopen the verdict"): Apple documents an aggregate focus-state read, OR a product decision to surface the app-relative fact — which requires contract renegotiation, permission prompt + usage description, Communication Notifications capability, real-hardware validation across macOS 12→current, and a `MACOS_*_VALIDATED` gate per the media pattern | Stub `src-tauri/src/commands/focus.rs:68-77` (read), `:96-99` (control error); verdict + reopen conditions `docs/plans/MACOS_FOCUS_FEASIBILITY.md` (verdict :14-17, :385-410; reopen :412-425); PR #73 |
| Focus | Linux | gated behind `LINUX_FOCUS_VALIDATED = false` | `LINUX_FOCUS_VALIDATED` (`src-tauri/src/commands/focus/linux.rs:45`) | Gate-off contract test passes (ran this compilation; asserts no env probe, no gio, no bus). 17 unit tests; `cargo test` 97/97 on WSL at PR #74 (STAGE6 focus checkpoint; re-run for this matrix). WSLg absence-path machinery probe (throwaway, not committed) is recorded in STAGE6 — explicitly NOT capability validation. Observation-only: `controllable: false` on every path; control stays Windows-only (`focus.rs:96-99`) | Validation checklist: STAGE6 focus checkpoint "Remaining validation work" + LINUX_FOCUS_FEASIBILITY "Validation checklist before the gate flips" (pinned GNOME X11+Wayland incl. ≥49, schema-less session guard, pinned Plasma 6.x, plasmashell-down bounded failure, per-version pins, idle cost) → flip const + gate test (`focus/linux.rs:467-491`) in same change; frontend capability ad is still Windows-only (`getFocusAssistMonitorSupport`, `systemMonitorRuntime.ts:107-115`) and needs the same change | `src-tauri/src/commands/focus/linux.rs:45,262-274` (gate), `:467-491` (gate test); dispatch `src-tauri/src/commands/focus.rs:58-64`; STAGE6 "Linux focus implementation checkpoint — 2026-10-25" (:381-399 checklist); `docs/plans/LINUX_FOCUS_FEASIBILITY.md:324-354` (checklist); PRs #74 (impl), #70 (research) |
| Downloads (folder observation; control) | Windows | real — automated coverage only (observation-only by design: no pause/resume/cancel, indeterminate rail, `ended_unknown` never labeled success/failure) | none (Windows-first path) | AUTOMATED coverage: Rust scan/classify/extension tests (`monitoring/mod.rs:306-357`) + provider tests; PR #32 truthfulness contract (Gate A). KNOWN_LIMITATIONS §3.2: required real-Windows browser matrix (Chrome `.crdownload`, Edge, Firefox `.part`, two concurrent, mid-download start, unavailable dir) **not recorded**; hardware/packaged evidence pending (KNOWN_LIMITATIONS §1.1/§1.2, §2) | Record the Week 1 Day 6 browser matrix (KNOWN_LIMITATIONS §3.2) plus packaged-build evidence; control commands are honest `success: false` stubs by design (`system.rs:224-236`) — no code gate | `src-tauri/src/monitoring/mod.rs:122-300` (Windows download monitor, 1s poll), `:302-304` (non-Windows no-op); `src-tauri/src/commands/system.rs:257-313` (`get_download_state`; `code:"unsupported"` off Windows `:301-312`), `:224-236` (control stubs); PR #32 (Gate A implementation checkpoint, 30-day plan); KNOWN_LIMITATIONS §3.1, §3.2 |
| Downloads | macOS | stub — unavailable by design | none | Bounded `unsupported` payload; frontend advertises `support: "unsupported"` off Windows (`getDownloadMonitorSupport`, `systemMonitorRuntime.ts:263-271`) so the provider never registers a listener; no feasibility research exists in the tree (mechanisms unresearched — recorded as unknown, not guessed) | A feasibility research note first (the STAGE6 stub-then-implement order used by Linux focus/media), then the gate pattern — nothing exists yet | Stub `src-tauri/src/commands/system.rs:301-312`; monitor no-op `src-tauri/src/monitoring/mod.rs:302-304`; frontend ad `src/runtime/system/systemMonitorRuntime.ts:263-271`; no research doc in tree |
| Downloads | Linux | stub — unavailable by design | none | Same bounded `unsupported` stub; same frontend Windows-only advertisement; Linux runtime behavior is outside the Windows MVP scope (KNOWN_LIMITATIONS §4); no research doc in tree | Same as macOS row (research note → gate pattern) | Same code citations as macOS row; KNOWN_LIMITATIONS §4 |
| Window policy (shadow, z-order, tool style, fullscreen avoidance) | Windows | real — automated coverage only (shell criteria 5a/5b/5c recorded PASS in the automated verification; 5d position restore IMPLEMENTED) | none (Windows-first path) | WINDOWS_SHELL_VERIFICATION.md (2026-09-05): fullscreen avoidance / lock position / always-float PASS (always-float after the `compute_overlay_policy` fix), position persistence automated evidence. Pending hardware evidence: restart/DPI/monitor-removal/two-monitor matrix (verification "Gaps documented"; KNOWN_LIMITATIONS §2.4); packaged evidence pending (§1.1/§1.2) | Record the physical Windows restart/DPI/multi-monitor matrix (KNOWN_LIMITATIONS §2.4) and packaged-build evidence; no code gate | `src-tauri/src/window/windows.rs:41-189` (Win32/DWM); policy selection `src-tauri/src/commands/window.rs:14-23`; overlay policy `src-tauri/src/commands/system.rs:57-99`; position persistence PR #36 (30-day plan checkpoint); `docs/qa/WINDOWS_SHELL_VERIFICATION.md` (summary :13-19, window :89-140, gaps :162-165); KNOWN_LIMITATIONS §2.4 |
| Window policy | macOS | stub — unavailable by design | none | `MacPolicy` is the Stage 6 TODO stub (all no-ops / `Ok(())` / `false`); no macOS research note exists in the tree (mechanisms unresearched — recorded as unknown) | A macOS feasibility note first (per the Linux precedent, PR #70/#73), then the gate pattern | Stub `src-tauri/src/window/macos.rs:1-34`; STAGE6 design rule: platform modules exist so the app compiles and returns explicit unsupported results (STAGE6_CROSS_PLATFORM_DESIGN.md:3, :15-16) |
| Window policy | Linux | gated behind `LINUX_WINDOW_VALIDATED = false` | `LINUX_WINDOW_VALIDATED` (`src-tauri/src/window/linux.rs:40`) | Gate-off contract test passes (ran this compilation). 15 unit tests (`cargo test` 80/80 at PR #64; 97/97 at HEAD). WSLg smoke probe (throwaway, not committed): x11rb connection/atoms/properties work, but WSLg advertises only partial EWMH (no ABOVE/BELOW/UTILITY atoms) — proves connection machinery, not policy effectiveness; z-order conservatively no-ops under WSLg even post-gate. Native Wayland: no XID → conservative no-op; XWayland is the supported path | Real Linux desktop with a full-EWMH window manager (KWin / Mutter / XFWM / wlroots-XWayland): XID resolution, raise/park via `_NET_WM_STATE`, UTILITY styling vs taskbar (map-time caveat), fullscreen tracking, ~1s exchange bound, watchdog spawn rate (STAGE6 remaining-validation list) → flip const + gate test (`window/linux.rs:551-562`) in same change | `src-tauri/src/window/linux.rs:40,44-76` (gate + impl), `:19-23` (Wayland limitation), `:551-562` (gate test); STAGE6 "Linux window policy implementation checkpoint — 2026-10-24" (WSLg smoke :250-263, remaining :265-279); PR #64 |
| System performance (CPU / memory / network rates) | Windows | real — automated coverage only | none (shared implementation, no platform gate) | AUTOMATED coverage: overlay-policy truth table + network-rate unit tests (`system.rs:322-414`); frontend provider advertises `support: "available"` (`realSystemPerformanceProvider.ts:68`). Pending: Day 12 verification of CPU/memory/download/upload ranges on a Windows machine (plan Day 12); resident unavailable display refined by PR #61 | Record the Day 12 hardware ranges + packaged-soak evidence (KNOWN_LIMITATIONS §5.1); no code gate | `src-tauri/src/commands/system.rs:14-55` (command), `:104-189` (network delta sampling); PR #61 (honest resident display); 30-day plan Day 12 |
| System performance | macOS | real (shared code path) — unverified on platform | none | No platform-specific code exists and none is claimed: the sysinfo-based command compiles for macOS and CI runs `cargo test` on macOS runners (KNOWN_LIMITATIONS §1.2), but no macOS runtime evidence of any kind is recorded in the tree | Real-Mac runtime evidence (or an explicit scope decision); any future platform-specific source would follow the STAGE6 gate pattern | Same shared code as Windows row (`src-tauri/src/commands/system.rs:14-55` — no `cfg` gates); KNOWN_LIMITATIONS §4 (compile-time support is not parity) |
| System performance | Linux | real (shared code path) — unverified on platform | none | Same shared implementation; compiles and unit-tests on Linux (97/97, re-run for this matrix); no Linux desktop runtime evidence recorded | Same as macOS row | Same shared code citations; `cargo test` 97/97 re-run for this matrix (WSL Ubuntu) |
| Tray (icon, click toggle, menu, i18n labels) | Windows | real — automated coverage only | none (shared Tauri implementation) | WINDOWS_SHELL_VERIFICATION: tray icon / click toggle / context menu PASS (code-level). Labels fixed to English + tooltip `Glance Bar` (PR #44), menu + in-window context menu follow the `language` preference (PRs #52, #53; KNOWN_LIMITATIONS §6). Pending: close-to-tray / toggle / menu after launch from an installed app and Explorer-restart recovery on physical Windows (KNOWN_LIMITATIONS §2.1); packaged evidence pending | Record the §2.1 tray-recovery matrix on physical + packaged Windows; no code gate | `src-tauri/src/tray.rs:22-53` (bounded label tables; ID/menu consts); attach at `lib.rs:322`; `docs/qa/WINDOWS_SHELL_VERIFICATION.md` tray section :48-65; PRs #44, #52, #53 (GLANCE_BAR_PLAN checkpoints; KNOWN_LIMITATIONS §6); KNOWN_LIMITATIONS §2.1 |
| Tray | macOS | real (shared code path) — unverified on platform | none | `attach_tray` runs on every platform via Tauri's cross-platform tray API (`lib.rs:322`); CI compiles it for macOS; no macOS tray runtime evidence recorded in the tree | Real-Mac runtime evidence; no macOS-specific tray code exists | Same shared code (`src-tauri/src/tray.rs`, `lib.rs:322`); KNOWN_LIMITATIONS §4 |
| Tray | Linux | real (shared code path) — unverified on platform | none | Deb packaging rehearsal (PR #66): `libayatana-appindicator3-1` declared as the tray backend dependency; the deb was built and inspected read-only but **never installed or launched** (PACKAGING_REHEARSAL "does NOT cover" list) | Install + launch evidence on a real Linux desktop first (the rehearsal explicitly does not cover packaged-app runtime behavior); Linux runtime is outside Windows MVP scope (KNOWN_LIMITATIONS §4) | `src-tauri/src/tray.rs`; `lib.rs:322`; `docs/qa/PACKAGING_REHEARSAL.md` (outcome :39-64, not-covered :75-92); PR #66; KNOWN_LIMITATIONS §1.1 |
| Preferences (persistence + settings propagation) | Windows | real — automated coverage only | none (shared implementation) | WINDOWS_SHELL_VERIFICATION: persist / load / toggle honoring PASS (code-level); automated round-trip tests incl. legacy + malformed JSON (`preferences.rs:76-152`); restart persistence after a full app restart on real hardware still pending (KNOWN_LIMITATIONS §2.3); packaged evidence pending | Record the §2.3 restart-persistence matrix; no code gate | `src-tauri/src/preferences.rs:13-59` (JSON in `app_config_dir`), load at `lib.rs:320`; `language` field + tray rebuild propagation `src-tauri/src/commands/window.rs:365-397`; `docs/qa/WINDOWS_SHELL_VERIFICATION.md` preferences :69-86; KNOWN_LIMITATIONS §2.3; PR #52 (language field) |
| Preferences | macOS | real (shared code path) — unverified on platform | none | Same platform-agnostic persistence; CI compiles/tests it for macOS; no macOS runtime evidence recorded | Real-Mac runtime evidence | Same shared code as Windows row; KNOWN_LIMITATIONS §4 |
| Preferences | Linux | real (shared code path) — unverified on platform | none | Same shared persistence; deb built (PR #66) but never installed/launched, so no packaged or desktop runtime evidence | Install/launch evidence on a real Linux desktop | Same shared code citations; PACKAGING_REHEARSAL not-covered list |
| Clipboard (read / write / 800ms monitor / URL open) | Windows | real — automated coverage only | none (ungated cross-platform code) | AUTOMATED coverage: provider/runtime tests (provider advertises `support: "available"` unconditionally, `realClipboardProvider.ts:46`); the 800ms arboard monitor and both commands have no `cfg` gates, so they compile and run on every target (CI compile + `cargo test` on all three OSes, KNOWN_LIMITATIONS §1.2). No clipboard-specific hardware gap is recorded in KNOWN_LIMITATIONS §1-6; packaged evidence pending generally (§1.2) | Packaged-build/soak evidence (KNOWN_LIMITATIONS §5.1) covers the clipboard surface like every other Windows path; no code gate | `src-tauri/src/commands/clipboard.rs:20-43` (arboard read/write, ungated); monitor `src-tauri/src/monitoring/mod.rs:26,30-53` (800ms, ungated), spawned `lib.rs:349`; `src/providers/impl/real/realClipboardProvider.ts:46`; `open_url_in_browser` is Windows-native (`explorer`, `clipboard.rs:8-17`) |
| Clipboard | macOS | real (shared code path) — unverified on platform | none | Same ungated arboard commands and monitor compile for macOS (CI), but no macOS runtime evidence is recorded; `open_url_in_browser` would fail on macOS: it hardcodes the Windows `explorer` binary inside an ungated command (`clipboard.rs:12-15`) | Real-Mac runtime evidence; `open_url_in_browser` needs a platform dispatch (or an explicit unsupported result) before any macOS claim | Same shared code citations as Windows row; Windows-only URL opener `src-tauri/src/commands/clipboard.rs:8-17`; KNOWN_LIMITATIONS §4 |
| Clipboard | Linux | real (shared code path) — unverified on platform | none | Same as macOS row: ungated code compiles and unit-tests on Linux (97/97, re-run for this matrix); no Linux desktop runtime evidence; the deb was never installed/launched (PACKAGING_REHEARSAL); same Windows-only `open_url_in_browser` caveat | Real-Linux-desktop install/launch evidence; same URL-opener fix as macOS row | Same shared code citations; `docs/qa/PACKAGING_REHEARSAL.md` not-covered list; `clipboard.rs:8-17` |
| Autostart (start at login) | Windows | real — automated coverage only | none (desktop-target command, no per-OS gate) | AUTOMATED coverage: commands delegate to `tauri_plugin_autostart` with failure mapped to bounded errors (`system.rs:194-218`); WINDOWS_SHELL_VERIFICATION autostart PASS (code-level, :143-149). Pending: `Start with Windows` registration surviving reboot and launching the app on physical Windows (KNOWN_LIMITATIONS §2.2); packaged evidence pending | Record the §2.2 reboot-survival matrix; no code gate | `src-tauri/src/commands/system.rs:194-218`; plugin init `lib.rs:315-318`; `docs/qa/WINDOWS_SHELL_VERIFICATION.md` autostart :143-149; KNOWN_LIMITATIONS §2.2 |
| Autostart | macOS | real (shared code path) — unverified on platform | none | Commands are gated to desktop targets only (`#[cfg(not(any(target_os = "android", target_os = "ios")))]`, `system.rs:194,202`) and the `MacosLauncher` is wired (`lib.rs:17`), so the surface exists on macOS — but no macOS runtime evidence is recorded in the tree | Real-Mac runtime evidence (login-item registration via the plugin); no macOS-specific autostart code exists | Same shared code as Windows row (`system.rs:194-218`, `lib.rs:17,315-318`); KNOWN_LIMITATIONS §4 |
| Autostart | Linux | real (shared code path) — unverified on platform | none | Same desktop-target command compiles on Linux (CI; 97/97 re-run); the deb declares no autostart-specific packaging surface (PACKAGING_REHEARSAL contents list); no Linux desktop runtime evidence | Real-Linux-desktop install/launch evidence (XDG autostart behavior of the plugin) | Same shared code citations; `docs/qa/PACKAGING_REHEARSAL.md` (contents :49-64); KNOWN_LIMITATIONS §4 |
| Developer states (npm / git / docker) | Windows | stub — unavailable by design (no native contract) | none | All three providers are registered in the production composition (`providerManager.ts:75-83`) and advertise `support: "unsupported"` (`realNpmProvider.ts:99`, `realGitProvider.ts:77`, `realDockerProvider.ts:95`); status checks report honest `not-implemented` unavailable results, they emit no events, and they never activate the developer card; aggregation refuses developer state from any event without an explicitly available native source (KNOWN_LIMITATIONS §3.5). PR #59 removed the earlier fabricated Stage 6 stubs | A native Tauri shell bridge (read `package.json`, run `git status`, run `docker ps`) must exist and prove availability before the developer card can render (KNOWN_LIMITATIONS §3.5); then the STAGE6 gate pattern | `src/providers/core/providerManager.ts:75-83`; `src/providers/impl/real/realNpmProvider.ts:99`, `realGitProvider.ts:77`, `realDockerProvider.ts:95`; KNOWN_LIMITATIONS §3.5; PR #59 |
| Developer states (npm / git / docker) | macOS | stub — unavailable by design (no native contract) | none | Identical to the Windows row: the absence is platform-agnostic — there is no native shell bridge on any OS, so the honest state is the same not-implemented result everywhere | Same as Windows row (native contract first; platform work only after) | Same citations as Windows row; KNOWN_LIMITATIONS §3.5 |
| Developer states (npm / git / docker) | Linux | stub — unavailable by design (no native contract) | none | Identical to the Windows row; the deb (PR #66) contains the same binary with the same not-implemented reporting, and it was never installed/launched | Same as Windows row | Same citations as Windows row; PACKAGING_REHEARSAL not-covered list |
| Update install & notification actions (`install_update`, `dismiss_notification`) | Windows | unsupported | none | The production update provider publishes no events. The showcase Update replay is a mock. Both native commands return `success: false`, and the UI reports failure when an action fails or its runtime is unavailable. | Implement and validate native observation and control before reporting support. | `src/providers/impl/real/realUpdateProvider.ts`, `src/providers/impl/mock/mockUpdateProvider.ts`, `src-tauri/src/commands/system.rs` |
| Update install & notification actions | macOS | stub — unavailable by design | none | Same provider and same native stubs on every target (no `cfg` gates; CI compiles them for macOS); no macOS evidence of any kind | Same as Windows row | Same citations as Windows row; KNOWN_LIMITATIONS §4 |
| Update install & notification actions | Linux | stub — unavailable by design | none | Same as macOS row; deb never installed/launched (PACKAGING_REHEARSAL) | Same as Windows row | Same citations as Windows row; PACKAGING_REHEARSAL not-covered list |

## Gate const index

Exhaustive search for gate-style consts (Rust: `grep -rn 'VALIDATED\|const
[A-Z_]*: bool = false' src-tauri/src --include='*.rs'`; TypeScript:
`grep -rn 'VALIDATED' src --include='*.ts' --include='*.tsx'`, no matches —
both run during this compilation) finds **exactly four**, one per gated row
above:

| Gate const | File:line | Capability × platform row | Gate-off contract test |
|---|---|---|---|
| `MPRIS_VALIDATED` | `src-tauri/src/media/linux.rs:28` | Media × Linux | `media::linux::tests::gate_keeps_the_capability_unsupported_by_default` (`media/linux.rs:633-652`; passed this compilation) |
| `MACOS_MEDIA_VALIDATED` | `src-tauri/src/media/macos.rs:62` | Media × macOS | `media::macos::tests::gate_keeps_the_capability_unsupported_by_default` (`media/macos.rs:413-433`; passed this compilation) |
| `LINUX_FOCUS_VALIDATED` | `src-tauri/src/commands/focus/linux.rs:45` | Focus × Linux | `commands::focus::linux::tests::gate_keeps_the_capability_unsupported_by_default` (`focus/linux.rs:467-491`; passed this compilation) |
| `LINUX_WINDOW_VALIDATED` | `src-tauri/src/window/linux.rs:40` | Window policy × Linux | `window::linux::tests::gate_keeps_the_policy_at_stub_behavior` (`window/linux.rs:551-562`; passed this compilation) |

Documented **non-const** gate decisions, so the index is complete:

- **macOS focus names no gate by design** — the feasibility verdict's
  condition for naming one is unmet (MACOS_FOCUS_FEASIBILITY.md "Verdict",
  "no `MACOS_FOCUS_VALIDATED` gate is named").
- **Frontend platform-support detectors act as capability gates** without
  being consts: `getFocusAssistMonitorSupport` (`src/runtime/system/systemMonitorRuntime.ts:107-115`)
  and `getDownloadMonitorSupport` (`:263-271`) are Windows-only detectors
  (`/Win/` on `navigator.platform`), so the focus and download providers
  advertise `unsupported` off-Windows regardless of backend state. Media
  (`realMediaSessionProvider.ts:75`) and clipboard
  (`realClipboardProvider.ts:46`) advertise `available` unconditionally and
  rely on the backend's bounded payloads.

## Maintenance rule

Update this matrix **in the same PR that changes a gate const, names a new
gate, or lands validation evidence** — mirroring the maintenance rules of
[STAGE6_CROSS_PLATFORM_DESIGN.md](STAGE6_CROSS_PLATFORM_DESIGN.md) (flip a
gate only together with recorded real-hardware evidence and the updated gate
test) and [KNOWN_LIMITATIONS.md](../release/KNOWN_LIMITATIONS.md) (update in
the same change that records new evidence). When a gate flips: change the
state to the verified form, move the evidence citation into the "Validation
evidence so far" column with the PR number, and empty the "What flips it
live" cell into the next concrete open step. When a capability is added,
renamed, or removed in code, add or retire its rows in the same change and
re-check the gate const index. Never mark a row with evidence this
repository does not record; if a fact is not in the tree, write `unknown`
rather than a plausible guess.
