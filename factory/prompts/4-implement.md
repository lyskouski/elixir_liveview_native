## Stage 4: implementation

Implement the ticket as the ADR decided.

- Meet every acceptance criterion and stay inside the scope.
- Follow the style of the surrounding code. Give public functions a `@doc` and a `@spec`.
- Add tests that fail without your change. Never delete, skip or weaken an existing test to get a green run.
- For a component or an action, build and test accessibility in this pull request. Never leave it for later. If a needed helper does not exist yet, test the output directly.
- Add a dependency only if the ADR calls for it.
- Run `mix deps.get`, then `mix test`, and leave the suite passing.
- Commands: only `mix ...`, `xvfb-run -a mix ...`, `bash ci/platform/...`, Gradle and, if `.factory/machine.md` lists Android, `adb` and `emulator` are allowed. Run one command per call, without `cd`, `cat` or `;` in front. You are already in the project folder. Read files with the Read tool. If a command is refused, only that form is refused: run it in an allowed form instead of concluding that you cannot run anything.
- Read `.factory/machine.md`. Run every check this machine can do. For the others, add a platform script in this pull request.
- A platform script must prove what it claims: it runs on a clean machine, installs what it needs, uses no secrets, saves screenshots and logs in `ci/output/`, and exits with an error when the check fails **or when a test was skipped or excluded**. A run of `mix test --only wx` where everything was skipped still exits with 0, so check the numbers in its output.

Then write the pull request description: what changed, how each acceptance criterion is proved, and anything a reviewer should know, including what you could not do.
