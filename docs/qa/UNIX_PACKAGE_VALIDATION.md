# Linux and macOS validation packages

Run **Actions → Linux and macOS validation packages → Run workflow** on the revision to validate, or push that revision to a branch under `platform-build/`. The jobs build the normal product from the event commit using the repository lockfiles. Each uploads its package and downloads that artifact by ID before the installation check. [Workflow](../../.github/workflows/platform-packages.yml)

| Target | Package | Hosted installation check |
|---|---|---|
| Ubuntu 24.04 x64 | Debian package | Installs through APT, verifies the application icon and launcher, and opens the installed Glance Bar desktop entry on an isolated D-Bus/Xvfb/Openbox desktop. Checks that `/usr/bin/glance-bar` owns a visible Glance Bar window and purges the package. |
| macOS 15 Apple Silicon | ZIP containing Glance Bar.app | Verifies the ad hoc signature and arm64 executable, opens the installed bundle and observes its window. Launches again with the login item's `--minimized` argument, checks that the process stays alive with the bar hidden, then reopens the same bundle through Launch Services and checks that the same PID displays the bar. Removes the test installation after exit. |

Download the `package-<target>-<commit>-attempt<N>` artifact from the run. Extract it, compare `commit.txt` with the requested revision, and run `shasum -a 256 --check SHA256SUMS` in that directory. On Ubuntu, install the listed .deb with `sudo apt install "./$(cat filename.txt)"`. On an Apple Silicon Mac, extract the ZIP with `ditto -x -k "$(cat filename.txt)" .` and open the app. The macOS package is ad hoc signed and has no Apple notarization ticket. Record any Gatekeeper prompt in a physical installation report.

The `smoke-<target>-<commit>-attempt<N>` artifact contains the installer and window observations. On macOS, the observer also clicks the menu-bar icon when the runner already grants event-posting access and exposes a unique status item owned by the application. The log records whether this click ran. The Finder reopen check runs independently. Physical desktop verification still covers unobserved tray actions, actual login after reboot, saved preferences, display changes and platform-specific providers. [Platform checklist](../plans/STAGE6_CROSS_PLATFORM_DESIGN.md)

## Linux MPRIS validation build

The additional `package-x86_64-unknown-linux-gnu-mpris-validation-<commit>-attempt<N>` artifact contains a .deb with an `mpris-validation` package version and a `feature.txt` manifest. This build opts into the Cargo feature `linux-mpris-validation`. The standard Linux artifact uses the default feature set. Install one flavor at a time on a test machine, since both own the same Debian package name and desktop entry.

The validation job opens the installed desktop entry on its own session bus, verifies the initial Resident card, plays a generated tagged FLAC with VLC and confirms the title through MPRIS. It reads the installed WebKit view through AT-SPI to check the title, artist and absence of playback buttons. After VLC exits, the Resident metrics must stay visible beyond the normal eight-second rotation. The associated smoke artifact contains the results. Physical Linux desktop and player coverage remains in the [platform checklist](../plans/STAGE6_CROSS_PLATFORM_DESIGN.md).
