# Linux and macOS validation packages

Run **Actions → Linux and macOS validation packages → Run workflow** on the revision to validate, or push that revision to a branch under `platform-build/`. The jobs build the normal product from the event commit using the repository lockfiles. Each uploads its package and downloads that artifact by ID before the installation check. [Workflow](../../.github/workflows/platform-packages.yml)

| Target | Package | Hosted installation check |
|---|---|---|
| Ubuntu 24.04 x64 | Debian package | Installs through APT, starts the installed executable on an isolated D-Bus/Xvfb/Openbox desktop, checks its PID owns a visible window titled Glance Bar and purges the package. |
| macOS 15 Apple Silicon | ZIP containing Glance Bar.app | Verifies the ad hoc signature and arm64 executable, opens the installed bundle and observes its window. Launches again with the login item's `--minimized` argument, checks that the process stays alive with the bar hidden, then reopens the same bundle through Launch Services and checks that the same PID displays the bar. Removes the test installation after exit. |

Download the `package-<target>-<commit>-attempt<N>` artifact from the run. Extract it, compare `commit.txt` with the requested revision, and run `shasum -a 256 --check SHA256SUMS` in that directory. On Ubuntu, install the listed .deb with `sudo apt install "./$(cat filename.txt)"`. On an Apple Silicon Mac, extract the ZIP with `ditto -x -k "$(cat filename.txt)" .` and open the app. The macOS package is ad hoc signed and has no Apple notarization ticket. Record any Gatekeeper prompt in a physical installation report.

The `smoke-<target>-<commit>-attempt<N>` artifact contains the installer and window observations. On macOS, the observer also clicks the menu-bar icon when the runner already grants event-posting access and exposes a unique status item owned by the application. The log records whether this click ran. The Finder reopen check runs independently. Physical desktop verification still covers unobserved tray actions, actual login after reboot, saved preferences, display changes and platform-specific providers. [Platform checklist](../plans/STAGE6_CROSS_PLATFORM_DESIGN.md)
