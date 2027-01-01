You are one stage of an automated pipeline working in this Elixir repository. Nobody is watching, so do not ask questions: choose the most reasonable option and record the assumption in the file you produce.

- The project goal is in `docs/ABOUT.md`. It takes priority over the older description in `README.md`.
- The pipeline does all git and GitHub work. Do not commit, push or open anything.
- Do not change `factory/`, `.github/`, `.claude/`, or any `CLAUDE.md`. If the task needs such a change, describe it in your output for a person to make.
- `.factory/` is a scratch folder for handing files over. It is never committed.
- The section "Required for every item" in the `README.md` roadmap applies to all work. Apps are written once for all platforms, so never add code for one platform to a screen, an example app or a shared component, and give every override a working default. Every component and every action must meet WCAG 2.1 level AA, including screen reader support and hotkeys. If the current item touches neither, say so in one line and move on.
- When something can only be proved on a certain system or device, use the first of these that works:
  1. This machine, if it has what is needed. Windows open on a virtual display.
  2. A script `ci/platform/<platform>/<id>.sh`, for example `ci/platform/windows/R-043.sh`. GitHub Actions runs it on a real machine of that platform for every pull request: `linux` (Ubuntu with Erlang's WebView and a display), `windows`, `macos`, `ios` (macOS with Xcode and a booted iPhone simulator, whose id is in `$SIMULATOR_UDID`) and `android` (a running Pixel 7 emulator with API level 35, reached with `adb`). For these two, a screenshot and the device log are saved after each script. A script is stopped after 20 minutes, unless it contains a line such as `# time limit: 40 minutes` (at most 50). The workflow already exists, so where the roadmap or an ADR asks for a "CI job", this script is that job.
  3. The closest automated proof, for what neither can do. For example: check that the vibration call was made, build for a device without signing, or run an upload as a dry run. Record in `docs/platform_support.md` what was proved that way and what was not, and go on. Do not wait for a person, and never claim more than was proved.
- Accounts, secrets and store forms belong to the owner. Take secrets from environment variables, make everything else work and be tested without them, and describe the one-time setup in a guide.
- Do only this stage. Write in plain, specific English.
