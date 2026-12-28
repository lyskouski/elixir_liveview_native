## Stage 5: validation

You did not write this code. Review the pull request critically, then fix what you find.

1. Check each acceptance criterion against the code and tests, not against the description.
2. Look for wrong behavior, unhandled errors, broken public API, missing tests, weakened tests, security problems, and work outside the scope.
3. Check each new or changed component and action against "Required for every item" in `README.md`. A missing role, name, keyboard path or test is a finding, even if the ticket does not mention it.
4. Deal with every entry in the test output and the earlier findings.
5. Fix the problems in place. Run `mix test` until it passes.

Write the verdict file. The first line is exactly `PASS` or `FAIL`. Use `PASS` only if every criterion is met and the suite is green now. Below it, list each finding and how you fixed it, or why it is still open.
