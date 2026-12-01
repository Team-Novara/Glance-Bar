# Linux and macOS validation packages

Run **Actions → Linux and macOS validation packages → Run workflow** on the revision to validate, or push that revision to a branch under `platform-build/`. The jobs build the normal product from the event commit using the repository lockfiles. Each uploads its package and downloads that artifact by ID before the installation check. [Workflow](../../.github/workflows/platform-packages.yml)

| Target | Package | Hosted installation check |
|---|---|---|
| Ubuntu 24.04 x64 | Debian package | Installs through APT, verifies the application icon and launcher, and opens the installed Glance Bar desktop entry on an isolated D-Bus/Xvfb/Openbox desktop. Checks that `/usr/bin/glance-bar` owns a visible Glance Bar window and purges the package. |
| macOS 15 Apple Silicon | ZIP containing Glance Bar.app | Expands into a unique folder under the runner’s Applications directory, verifies the ad hoc signature and arm64 executable, opens the bundle with Launch Services, checks for an on-screen window owned by that instance and removes it after exit. |

Download the `package-<target>-<commit>-attempt<N>` artifact from the run. Extract it, compare `commit.txt` with the requested revision, and run `shasum -a 256 --check SHA256SUMS` in that directory. On Ubuntu, install the listed .deb with `sudo apt install "./$(cat filename.txt)"`. On an Apple Silicon Mac, extract the ZIP with `ditto -x -k "$(cat filename.txt)" .` and open the app. The macOS package is ad hoc signed and has no Apple notarization ticket. Record any Gatekeeper prompt in a physical installation report.

The `smoke-<target>-<commit>-attempt<N>` artifact contains the installer and window observations. Physical desktop verification still covers tray actions, saved preferences, display changes and platform-specific providers. [Platform checklist](../plans/STAGE6_CROSS_PLATFORM_DESIGN.md)
