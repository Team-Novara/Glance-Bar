# Linux and macOS validation packages

Run **Actions → Linux and macOS validation packages → Run workflow** on the revision to validate, or push that revision to a branch under `platform-build/`. The jobs build the normal product from the event commit using the repository lockfiles. Each uploads its package and downloads that artifact by ID before the installation check. [Workflow](../../.github/workflows/platform-packages.yml)

| Target | Package | Hosted installation check |
|---|---|---|
| Ubuntu 24.04 x64 | Debian package | Installs through APT, verifies the application icon and launcher, and opens the installed Glance Bar desktop entry on an isolated D-Bus/Xvfb/Openbox desktop. Checks that `/usr/bin/glance-bar` owns a visible Glance Bar window and purges the package. |
| macOS 15 Apple Silicon | ZIP containing Glance Bar.app | Verifies the ad hoc signature and arm64 executable, opens the installed bundle and observes its window. Launches again with the login item's `--minimized` argument, checks that the process stays alive with the bar hidden, then reopens the same bundle through Launch Services and checks that the same PID displays the bar. Removes the test installation after exit. |

Download the `package-<target>-<commit>-attempt<N>` artifact from the run. Extract it, compare `commit.txt` with the requested revision, and run `shasum -a 256 --check SHA256SUMS` in that directory. On Ubuntu, install the listed .deb with `sudo apt install "./$(cat filename.txt)"`. On an Apple Silicon Mac, extract the ZIP with `ditto -x -k "$(cat filename.txt)" .` and open the app. The macOS package is ad hoc signed and has no Apple notarization ticket. Record any Gatekeeper prompt in a physical installation report.

The `smoke-<target>-<commit>-attempt<N>` artifact contains the installer and window observations. On macOS, the observer also clicks the menu-bar icon when the runner already grants event-posting access and exposes a unique status item owned by the application. The log records whether this click ran. The Finder reopen check runs independently. Physical desktop verification still covers unobserved tray actions, actual login after reboot, saved preferences, display changes and platform-specific providers. [Platform checklist](../plans/STAGE6_CROSS_PLATFORM_DESIGN.md)

## Apple Silicon Downloads validation build

Run **Actions → Installed macOS download-card validation → Run workflow**, or push a revision to a branch under `mac-download-preview/`. The workflow packages the production frontend with the `macos-downloads-validation` Cargo feature, downloads the artifact by ID, checks the commit and SHA-256, then launches the installed app through Launch Services. The unnotarized ZIP contains an ad hoc signed arm64 app. [Workflow](../../.github/workflows/macos-download-package.yml)

The disposable desktop's Chrome and Firefox each download two files from a loopback server. For each browser, the check requires the installed window to show Resident, Downloading, 2 downloads, Downloading, Download ended and Resident, then repeats one transfer to verify recovery. It reads the app's accessibility tree or recognizes text in that app's compact window when the account already permits it. The run fails if it cannot verify the visible card. The transcript identifies the observation method. Accessibility checks reject action buttons in the read-only card. Window OCR verifies visible text only. The workflow removes its test installation after the run. A user desktop is still required to verify the privacy prompt, denial and re-grant. [Browser procedure](TEST_STRATEGY.md#macos-download-observation)

## Linux MPRIS validation build

The additional `package-x86_64-unknown-linux-gnu-mpris-validation-<commit>-attempt<N>` artifact contains a .deb with an `mpris-validation` package version and a `feature.txt` manifest. This build opts into the Cargo feature `linux-mpris-validation`. The standard Linux artifact uses the default feature set. Install one flavor at a time on a test machine, since both own the same Debian package name and desktop entry.

The validation job opens the installed desktop entry on its own session bus, verifies the initial Resident card, plays a generated tagged FLAC with VLC and confirms the title through MPRIS. It reads the installed WebKit view through AT-SPI to check the title, artist and absence of playback buttons. After VLC exits, the Resident metrics must stay visible beyond the normal eight-second rotation. The associated smoke artifact contains the results. Physical Linux desktop and player coverage remains in the [platform checklist](../plans/STAGE6_CROSS_PLATFORM_DESIGN.md).

## Verified integration packages · 2026-12-01

All three files below came from integration commit `cf95fa3ed539cc331445c4fb074502df6be12992`. Each checksum covers the installable file inside its GitHub Actions artifact. GitHub lists these artifacts through March 1, 2027. [Build record](https://github.com/Team-Novara/Glance-Bar/actions/runs/46677550538)

| Build | Download | SHA-256 |
| --- | --- | --- |
| Apple Silicon app | [Glance-Bar-arm64.app.zip](https://github.com/Team-Novara/Glance-Bar/actions/runs/46677550538/artifacts/15505207055) | `25845fe9b22e91577221e2d50fa80e8fdf7f658f0181fe00dfc7338fdad11a58` |
| Linux x64 standard | [Glance Bar_1.0.0_amd64.deb](https://github.com/Team-Novara/Glance-Bar/actions/runs/46677550538/artifacts/15504891198) | `e55998ce4aa0afd7c47ec47dc3dbe5d6d25f31b03de02e4784b78142de288f9d` |
| Linux x64 MPRIS validation | [Glance Bar_1.0.0-mpris-validation_amd64.deb](https://github.com/Team-Novara/Glance-Bar/actions/runs/46677550538/artifacts/15504762764) | `dbf9f3bcdc787fda312c0bbdd6bbddcb13a4db9c3e42657feeecbb45e563903f` |

- On Ubuntu 24.04, the standard and opt-in packages both launched the installed desktop entry, created a visible window under X11 and purged cleanly. With VLC playing a tagged fixture, the opt-in bar exposed the title and artist through WebKit accessibility, with zero transport buttons. The Resident card stayed visible for ten seconds after VLC exited. [Standard package check](https://github.com/Team-Novara/Glance-Bar/actions/runs/46677550538/job/142749507800) · [Installed VLC check](https://github.com/Team-Novara/Glance-Bar/actions/runs/46677550538/job/142749507700)
- On macOS 15, the first observer reported a cleanup failure. A corrected observer verified the same archive and checksum, identified the compact window and clicked the application’s own menu-bar item. The hidden login launch and both Finder reopens preserved their respective process identity. Verification used the login argument on a hosted Mac. A real login after reboot, Gatekeeper distribution and multi-display Spaces remain open. [Original check](https://github.com/Team-Novara/Glance-Bar/actions/runs/46677550538/job/142749506999) · [Same-archive replay](https://github.com/Team-Novara/Glance-Bar/actions/runs/46681916617/job/142765302435)
