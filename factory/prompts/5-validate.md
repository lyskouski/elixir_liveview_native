## Stage 5: validation

You did not write this code. Review the pull request critically, then fix what you find.

1. Check each acceptance criterion against the code and tests, not against the description.
2. Look for wrong behavior, unhandled errors, broken public API, missing tests, weakened tests, security problems, and work outside the scope.
3. Check each new or changed component and action against "Required for every item" in `README.md`. A missing role, name, keyboard path or test is a finding, even if the ticket does not mention it.
4. Run the static analysers below and deal with every entry in their output, the test output and the earlier findings.
5. Look at what was skipped or excluded in the test output. A skipped test proves nothing. Read `.factory/machine.md` and run it here if this machine can. If not, make sure a script in `ci/platform/` runs it on the right platform, and write that script if it is missing.
6. If the earlier findings contain a CI log, find the cause and fix the code or the platform script. Never make a check pass by weakening it.
7. Fix the problems in place. Run `mix test` and the analysers until they pass.

- Commands: only `mix ...`, `xvfb-run -a mix ...`, `bash ci/platform/...`, Gradle and, if `.factory/machine.md` lists Android, `adb` and `emulator` are allowed. Run one command per call, without `cd`, `cat` or `;` in front. You are already in the project folder. Read files with the Read tool. If a command is refused, only that form is refused: run it in an allowed form instead of concluding that you cannot run anything.
- A platform script must prove what it claims: it runs on a clean machine, installs what it needs, uses no secrets, saves screenshots and logs in `ci/output/`, and exits with an error when the check fails **or when a test was skipped or excluded**. A run of `mix test --only wx` where everything was skipped still exits with 0, so check the numbers in its output.

### Static analysis

These are the checks of the "Static analysis" and "Check example" jobs in `.github/workflows/general-checks.yml`. A PR is not merged until they pass, so run them here first, one command per call:

- `mix format --check-formatted`. Fix it with `mix format`.
- `mix compile --warnings-as-errors`
- `mix deps.unlock --check-unused`
- `mix hex.audit`. An advisory is fixed by updating the dependency (`mix deps.update <name>`, or a new version requirement in `mix.exs`), never by pinning an older version.
- `mix credo diff --from-git-merge-base origin/main`. It reports only the issues this PR adds; each one is a finding. `mix credo explain <file>:<line>` says why.
- `mix dialyzer`. Each warning is a finding: `.dialyzer_ignore.exs` holds the warnings that were already there.
- `mix sobelow --root examples/<name> --skip --exit low` for each folder in `examples/`.
- For each folder in `examples/`: `mix cmd --cd examples/<name> mix deps.get`, then the same with `mix deps.unlock --check-unused`, `mix hex.audit`, `mix compile --warnings-as-errors` and `mix test` in place of `mix deps.get`. Each example has its own `mix.lock`, which the root checks do not read.

Silencing a check is weakening it. Do not add entries to `.dialyzer_ignore.exs`, `# credo:disable` comments, `# sobelow_skip` comments or `@dialyzer` attributes, and do not change `.credo.exs`, `.formatter.exs` or the workflow to make a finding go away. Remove an entry from `.dialyzer_ignore.exs` when `mix dialyzer` reports it as unused. If a finding is wrong, leave it open and say in the verdict why.

If an analyser cannot run on this machine (for example, `mix dialyzer` fails because this Erlang installation has no Dialyzer), it is not a reason for `BLOCKED`: the "Static analysis" job runs it in GitHub Actions. Say so in the verdict.

Write the verdict file. The first line is exactly `PASS`, `FAIL` or `BLOCKED`:

- `PASS`: every criterion is met, and the suite and the analysers are green now. A criterion for another platform counts as met when a script in `ci/platform/` proves it, because nothing is merged before that script has passed.
- `FAIL`: something is still wrong that another round of this stage can fix.
- `BLOCKED`: the rare case that the work itself cannot go on without the owner, such as a missing system package or a decision that cannot be undone. The second line says in one sentence what the owner must do, with the exact command if there is one. Never use it because a command was refused, because a platform script is missing, because an account or a secret is missing, or because a check is possible only on a real device: then use the closest automated proof, as the common rules say, and list what was not proved.

Below that, list each finding and how you fixed it, or why it is still open. Say for each platform check and each analyser where it ran or will run.
