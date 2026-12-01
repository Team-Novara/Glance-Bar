# Product Roadmap

The first milestone is a Windows candidate that shows downloads as they happen, honors the selected card and keeps clipboard text private. The execution plan tracks the individual PRs and their acceptance checks. [Unified execution plan](../plans/GLANCE_BAR_PLAN.md)

## Delivery milestones — 2026-12-01

1. **Windows candidate.** Repair the desktop event and card-selection paths, keep simulated updates in the showcase, and reduce clipboard activity to a brief “Copied” notice. Build an installer from the commit that passes the release precheck.
2. **Windows validation and limited release.** On the available self-test machine, exercise media, downloads and focus in the installed app, verify tray and restart recovery, and complete a six-hour workday run. Recruit three testers for two sessions each. Their findings and the evidence for the candidate determine the release decision. [MVP launch criteria](MVP_LAUNCH_PLAN.md)
3. **Linux desktop.** After Windows self-testing, validate the installed package and read-only media on a real Linux desktop. Follow with X11 window behavior and GNOME/KDE focus observation. Each capability ships for the configurations verified.
4. **macOS desktop.** Validate installation, tray recall and preferences on a Mac. Scope read-only media support from a two-player test of whether the app can observe another application's session.

Windows tester recruitment and access to a Linux desktop and a Mac are still pending. Use tester feedback to refine card clarity and provider health reporting. Track platform support against recorded behavior and fallback on each target. [Platform capability matrix](../plans/PLATFORM_CAPABILITY_MATRIX.md)
