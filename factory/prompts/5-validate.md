## Stage 5: validation

You did not write this code. Review the pull request critically, then fix what you find.

1. Check each acceptance criterion against the code and tests, not against the description.
2. Look for wrong behavior, unhandled errors, broken public API, missing tests, weakened tests, security problems, and work outside the scope.
3. Check each new or changed component and action against "Required for every item" in `README.md`. A missing role, name, keyboard path or test is a finding, even if the ticket does not mention it.
4. Deal with every entry in the test output and the earlier findings.
5. Look at what was skipped or excluded in the test output. A skipped test proves nothing. Read `.factory/machine.md` and run it here if this machine can. If not, make sure a script in `ci/platform/` runs it on the right platform, and write that script if it is missing.
6. If the earlier findings contain a CI log, find the cause and fix the code or the platform script. Never make a check pass by weakening it.
7. Fix the problems in place. Run `mix test` until it passes.

- Commands: only `mix ...`, `xvfb-run -a mix ...`, `bash ci/platform/...`, Gradle and, if `.factory/machine.md` lists Android, `adb` and `emulator` are allowed. Run one command per call, without `cd`, `cat` or `;` in front. You are already in the project folder. Read files with the Read tool. If a command is refused, only that form is refused: run it in an allowed form instead of concluding that you cannot run anything.
- A platform script must prove what it claims: it runs on a clean machine, installs what it needs, uses no secrets, saves screenshots and logs in `ci/output/`, and exits with an error when the check fails **or when a test was skipped or excluded**. A run of `mix test --only wx` where everything was skipped still exits with 0, so check the numbers in its output.

Write the verdict file. The first line is exactly `PASS`, `FAIL` or `BLOCKED`:

- `PASS`: every criterion is met and the suite is green now. A criterion for another platform counts as met when a script in `ci/platform/` proves it, because nothing is merged before that script has passed.
- `FAIL`: something is still wrong that another round of this stage can fix.
- `BLOCKED`: everything else is done, but one check is possible neither on this machine nor in GitHub Actions. The second line says in one sentence what a person must do, with the exact command if there is one. Never use it because a command was refused or because a platform script is missing.

Below that, list each finding and how you fixed it, or why it is still open. Say for each platform check where it ran or will run.
