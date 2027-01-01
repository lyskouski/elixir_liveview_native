# AI factory

A systemd user timer runs `run.sh tick` every 10 minutes. Each tick runs one stage, and each stage is one Claude Code request, so at most 6 per hour.

| Stage | Claude request | What the script does with the result |
|---|---|---|
| 1 | Roadmap from `docs/ABOUT.md` | Pushes it to `README.md` on main (once per project) |
| 2 | Ticket for the first open roadmap item | Opens one GitHub issue |
| 3 | ADR in `docs/adr/` | Pushes it to the ticket's branch |
| 4 | Implementation and tests | Pushes, opens the PR |
| 5 | Review in a fresh context, with fixes | Runs `mix test`, comments the verdict, waits for the platform checks, repeats if not passed |
| 6 | Page in `docs/implementation-flow/` | Removes the finished roadmap item, waits for CI, squash-merges |

Stages 2 to 6 then repeat for the next item, until the roadmap is empty.

## Setup

1. Put a GitHub token of the support@tercad.pl account in `.git/config` as `token` under `[user]`, then run `chmod 600 .git/config`.
   - The account owns the repository: fine-grained token for this repository with Contents, Issues and Pull requests (read and write) and Actions (read).
   - The account is only a collaborator: classic token with the `public_repo` scope.
2. Enable GitHub Actions for the repository. Forks have it switched off at first.
3. Install `gh`, `jq` and Claude Code, and sign in to Claude Code once (`claude`). Install Elixir, which includes `mix`, in the same versions as CI (Ubuntu):

       curl -fsSO https://elixir-lang.org/install.sh
       sh install.sh elixir@1.17.0 otp@27.1.2
       echo 'export PATH="$HOME/.elixir-install/installs/otp/27.1.2/bin:$HOME/.elixir-install/installs/elixir/1.17.0-otp-27/bin:$PATH"' >> ~/.bashrc
       source ~/.bashrc
       mix local.hex --force && mix local.rebar --force

4. Check: `bash factory/run.sh doctor`
5. Start: `bash factory/install.sh`

## Commands

    bash factory/run.sh status    # stage, ticket, last log lines
    bash factory/run.sh pause     # finish the current stage, then stop
    bash factory/run.sh resume    # continue, also after a halt
    bash factory/run.sh hint "…"  # advice for the next validation of the current ticket
    bash factory/run.sh tick      # run one stage now
    systemctl --user disable --now elixir-factory.timer

A user timer stops at logout. To keep it running: `loginctl enable-linger`.

## Settings

Put these in `~/.config/elixir-factory.env`:

| Variable | Default | Meaning |
|---|---|---|
| `FACTORY_PAUSE_AFTER_PLAN` | 0 | 1 = stop after the roadmap so you can edit it |
| `FACTORY_EFFORT` | medium | Claude Code effort level |
| `FACTORY_MODEL` | your default | For example `opus` or `sonnet` |
| `FACTORY_MAX_SESSION` | 80 | Start no request while more than this % of the 5-hour Claude limit is used. 100 = no check |
| `FACTORY_MAX_WEEK` | 80 | The same for the weekly limit (all models). 100 = no check |
| `FACTORY_MAX_PER_HOUR` | 6 | Hard limit, also for manual ticks |
| `FACTORY_MAX_ATTEMPTS` | 3 | Failures before it halts |
| `FACTORY_MAX_CI_FIXES` | 6 | How often red CI may send one task back before it halts |
| `FACTORY_QUEUE_WAIT` | 15 | Minutes a platform job may wait for a machine before it is ignored |
| `FACTORY_USE_PHONE` | 0 | 1 = tests may use a connected Android phone |
| `FACTORY_MAX_TURNS` | 200 | Turns per request |
| `FACTORY_MAX_CONTINUES` | 3 | How often one stage is continued before it counts as failed |

## Checks that need a certain system or device

Stages 4 and 5 use the first option that works:

1. **This computer.** The script tells Claude what is available: a virtual display, Erlang's WebView, Android emulators, browsers. Windows open on the virtual display, not on your desktop. `bash factory/run.sh doctor` shows the same list. For desktop windows, install `erlang-wx` and `xvfb`.
2. **GitHub Actions.** Claude adds a script such as `ci/platform/windows/R-043.sh`, and the workflow `Platform checks` runs it on Linux, Windows, macOS, an iOS simulator or an Android emulator. The next stage starts only when the checks have passed. If one fails, its log goes back to stage 5. Claude writes the scripts but cannot change the workflow.
   The mobile smoke tests in `ci/smoke/` open the counter example in the browser of a Pixel 7 emulator and an iPhone simulator, and pass when its LiveView connects. They run on `main`, and by hand under Actions → Platform checks → Run workflow → `mobile`. They do not run on pull requests, so a slow emulator cannot hold up the factory.
   A platform job that never got a machine, or that you cancelled, is ignored: the factory goes on and says so in a comment on the PR. It is not ignored if the PR adds or changes a check for that platform, or if no platform passed at all. Then the job is started again. A job that failed or hung is never ignored.
3. **You.** If neither can check it, the factory halts at once and says what to do. After that: `bash factory/run.sh resume`.

A connected Android phone is not used unless you set `FACTORY_USE_PHONE=1`. Tests may then install apps and run commands on it.

## Claude limits

Before each stage the factory asks Claude Code how much of the 5-hour session limit and of the weekly limit is used (`claude -p "/usage"`, which costs no tokens). Your own Claude use counts too. If either is over 80%, it starts nothing and checks again every 10 minutes, so it continues after the reset. If that answer cannot be read, it uses the figure that its last request reported.

A stage that is already running is not stopped at 80%. If it runs into a limit, 5-hour or weekly, it is continued after the reset and is not counted as a failure.

## Long stages

A stage that runs out of turns, time or plan limit, or is cut off by a restart of the computer, is not started again. The factory keeps its files and its Claude session and continues it on the next tick, up to 3 times. Each continuation counts as a request.

## Safeguards

- It works in its own clone in `~/.local/share/elixir-factory`, so your checkout is not touched. Logs are there too.
- Claude only edits files and runs `mix`, the platform scripts, Gradle and Android emulators. The script does all git and GitHub work, and the token is not in Claude's environment.
- Changes to `factory/`, `.github/`, `.claude/`, or `CLAUDE.md` are refused.
- Nothing merges unless `mix test` and CI are green and the verdict is PASS.
- `mix` runs generated code as your user, which can read your files. Use a separate Linux user if that matters to you.
