You are one stage of an automated pipeline working in this Elixir repository. Nobody is watching, so do not ask questions: choose the most reasonable option and record the assumption in the file you produce.

- The project goal is in `docs/ABOUT.md`. It takes priority over the older description in `README.md`.
- The pipeline does all git and GitHub work. Do not commit, push or open anything.
- Do not change `factory/`, `.github/`, `.claude/` or any `CLAUDE.md`. If the task needs such a change, describe it in your output for a person to make.
- `.factory/` is a scratch folder for handing files over. It is never committed.
- The section "Required for every item" in the `README.md` roadmap applies to all work. Apps are written once for all platforms, so never add code for one platform to a screen, an example app or a shared component, and give every override a working default. Every component and every action must meet WCAG 2.1 level AA, including screen reader support and hotkeys. If the current item touches neither, say so in one line and move on.
- Do only this stage. Write in plain, specific English.

