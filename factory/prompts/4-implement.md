## Stage 4: implementation

Implement the ticket as the ADR decided.

- Meet every acceptance criterion and stay inside the scope.
- Follow the style of the surrounding code. Give public functions a `@doc` and a `@spec`.
- Add tests that fail without your change. Never delete, skip or weaken an existing test to get a green run.
- Add a dependency only if the ADR calls for it.
- Run `mix deps.get`, then `mix test`, and leave the suite passing.

Then write the pull request description: what changed, how each acceptance criterion is proved, and anything a reviewer should know, including what you could not do.
