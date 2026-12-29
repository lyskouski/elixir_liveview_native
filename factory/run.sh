#!/usr/bin/env bash
# AI factory: one call to `tick` = one stage = at most one Claude Code request.
# Usage: bash factory/run.sh doctor|tick|status|pause|resume
set -euo pipefail
unset GH_TOKEN GITHUB_TOKEN   # never inherit a token; gh gets its own below

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROMPTS="$SRC/factory/prompts"
HOME_DIR="${FACTORY_HOME:-$HOME/.local/share/elixir-factory}"
STATE="$HOME_DIR/state"; WORK="$HOME_DIR/repo"; LOGS="$HOME_DIR/logs"; OUT="$WORK/.factory"

MAX_PER_HOUR="${FACTORY_MAX_PER_HOUR:-6}"
MAX_ATTEMPTS="${FACTORY_MAX_ATTEMPTS:-3}"
EFFORT="${FACTORY_EFFORT:-medium}"
MAX_SESSION="${FACTORY_MAX_SESSION:-80}"       # % of the 5-hour Claude limit; 100 = no check
MODEL="${FACTORY_MODEL:-}"                    # empty = your Claude Code default
MAX_TURNS="${FACTORY_MAX_TURNS:-120}"
STAGE_TIMEOUT="${FACTORY_STAGE_TIMEOUT:-45m}"
CI_WAIT="${FACTORY_CI_WAIT:-480}"             # seconds to wait for CI per tick
PAUSE_AFTER_PLAN="${FACTORY_PAUSE_AFTER_PLAN:-0}"
BASE=main
LATER=75                                      # exit code: not a failure, try next tick

mkdir -p "$STATE" "$LOGS"; chmod 700 "$HOME_DIR" "$STATE"

say()  { printf '%s %s\n' "$(date '+%F %T')" "$*" | tee -a "$LOGS/factory.log" >&2; }
fail() { say "FAIL: $*"; printf '%s\n' "$*" > "$STATE/LAST_ERROR"; exit 1; }
get()  { cat "$STATE/$1" 2>/dev/null || printf '%s' "${2:-}"; }
put()  { printf '%s' "$2" > "$STATE/$1"; }
halt() { printf '%s\n' "$*" > "$STATE/HALT"; say "HALTED: $*"; }

# --- identity: everything comes from the project's own .git/config ----------
cfg() { git -C "$SRC" config --local --get "$1" || true; }
NAME="$(cfg user.name)"; EMAIL="$(cfg user.email)"; SSH_CMD="$(cfg core.sshCommand)"
ORIGIN="$(cfg remote.origin.url)"
REPO="$(sed -E 's#^(git@github.com:|ssh://git@github.com/|https://([^@/]*@)?github.com/)##; s#\.git$##' <<<"$ORIGIN")"
REPO="${FACTORY_REPO:-$REPO}"
TOKEN="$(cfg user.token)"; TOKEN="${TOKEN:-$(cfg github.token)}"; TOKEN="${TOKEN:-$(cfg user.pssw)}"

need_token() {
  [[ "$TOKEN" =~ ^(ghp_|github_pat_) ]] || fail "no GitHub token in .git/config (expected user.token, starting with github_pat_ or ghp_)"
}
# The token reaches gh only. Claude and mix never get it in their environment.
github() { GH_TOKEN="$TOKEN" GH_PROMPT_DISABLED=1 gh "$@"; }
g() { git -C "$WORK" -c core.hooksPath=/dev/null "$@"; }
if [[ -n "$SSH_CMD" ]]; then export GIT_SSH_COMMAND="$SSH_CMD -o BatchMode=yes"; fi

sync_repo() {
  [[ -d "$WORK/.git" ]] || git clone -q "$ORIGIN" "$WORK"
  g config user.name "$NAME"; g config user.email "$EMAIL"
  grep -qx '/.factory/' "$WORK/.git/info/exclude" || echo '/.factory/' >> "$WORK/.git/info/exclude"
  g fetch -q --prune origin
  g reset -q --hard; g clean -qfd
  rm -rf "$OUT"; mkdir -p "$OUT"
}
on_base()   { g checkout -q -B "$BASE" "origin/$BASE"; }
on_branch() { g checkout -q -B "$(get BRANCH)" "origin/$(get BRANCH)"; }

# --- Claude plan limits -----------------------------------------------------
# Prints "<percent> <reset text>" for the 5-hour session, or nothing if unknown.
session_usage() {
  local text pct at
  # Current figure, your own Claude Code and claude.ai use included. Costs no tokens.
  text="$(cd "$HOME_DIR" && timeout 60 claude -p "/usage" --output-format json --setting-sources user \
    --strict-mcp-config --no-session-persistence 2>/dev/null </dev/null | jq -r '.result // empty' 2>/dev/null || true)"
  pct="$(sed -nE 's/^ *Current session: *([0-9]+)(\.[0-9]+)?% used.*/\1/p' <<<"$text" | head -n1)"
  if [[ -n "$pct" ]]; then
    echo "$pct $(sed -nE 's/^ *Current session:.*resets (.*)$/\1/p' <<<"$text" | head -n1)"; return
  fi
  # Fallback: what the last factory request reported, until that session resets.
  read -r pct at <<<"$(get SESSION)" || true
  if [[ "$pct" =~ ^[0-9]+$ && "$at" =~ ^[0-9]+$ ]] && (( at > $(date +%s) )); then
    echo "$pct $(date -d "@$at" '+%F %H:%M')"
  fi
}
session_ok() {
  local now until pct reset; now=$(date +%s); until="$(get WAIT_UNTIL 0)"
  if (( until > now )); then say "Claude limit reached, waiting until $(date -d "@$until" '+%F %H:%M')"; return 1; fi
  (( MAX_SESSION < 100 )) || return 0
  read -r pct reset <<<"$(session_usage)" || true
  if [[ -z "$pct" ]]; then say "session usage is unknown, continuing"; return 0; fi
  if (( pct > MAX_SESSION )); then say "session limit is ${pct}% used (over ${MAX_SESSION}%), waiting for the reset: ${reset:-time unknown}"; return 1; fi
}
# Remember the limits that a request reported. Returns 1 if it was refused by a limit.
note_limits() {
  local info; info="$(jq -Rc 'fromjson? | select(.type=="rate_limit_event") | .rate_limit_info' "$1" 2>/dev/null | tail -n1)"
  [[ -n "$info" ]] || return 0
  local five; five="$(jq -r '.unifiedWindows.five_hour // empty | "\(.utilization*100|floor) \(.resetsAt|floor)"' <<<"$info" 2>/dev/null || true)"
  if [[ -n "$five" ]]; then put SESSION "$five"; fi
  local at; at="$(jq -r 'select(.status=="rejected" and .isUsingOverage!=true) | .resetsAt // empty | floor' <<<"$info" 2>/dev/null || true)"
  if [[ -n "$at" ]] && (( at > $(date +%s) )); then put WAIT_UNTIL "$at"; return 1; fi
}

# --- the one place a Claude request is spent --------------------------------
budget_ok() {
  local now; now=$(date +%s); touch "$STATE/ledger"
  # 100 s of slack so a 10-minute timer with jitter is not refused its 6th run
  awk -v n="$now" 'n-$1 < 3500' "$STATE/ledger" > "$STATE/ledger.new"
  mv "$STATE/ledger.new" "$STATE/ledger"
  (( $(wc -l < "$STATE/ledger") < MAX_PER_HOUR ))
}
ask() {  # ask <prompt-file> <inputs-text> [extra allowed tools...]
  local prompt="$1" inputs="$2"; shift 2
  budget_ok || { say "hourly limit of $MAX_PER_HOUR reached, waiting"; exit "$LATER"; }
  date +%s >> "$STATE/ledger"
  local rc=0 log tools="Read,Edit,Write,Glob,Grep"; log="$LOGS/$(date +%Y%m%d-%H%M%S)-${prompt%.md}.jsonl"
  (( $# )) && tools+=",Bash"
  local args=(-p --output-format stream-json --verbose --effort "$EFFORT" --max-turns "$MAX_TURNS"
    --permission-mode dontAsk --setting-sources user --strict-mcp-config
    --tools "$tools" --allowedTools "Read(./**)" "Edit(./**)" Glob Grep "$@")
  [[ -n "$MODEL" ]] && args+=(--model "$MODEL")
  say "Claude request: $prompt"
  { cat "$PROMPTS/common.md" "$PROMPTS/$prompt"; printf '\n## Inputs\n\n%s\n' "$inputs"; } |
    ( cd "$WORK" && env -u GH_TOKEN -u GITHUB_TOKEN timeout "$STAGE_TIMEOUT" claude "${args[@]}" ) > "$log" 2>&1 || rc=$?
  # Running into a plan limit is not a failure of the stage: repeat it after the reset.
  if ! note_limits "$log"; then say "Claude limit reached during the request"; exit "$LATER"; fi
  if [[ $rc != 0 ]] || [[ "$(jq -Rr 'fromjson? | select(.type=="result") | .is_error' "$log" | tail -n1)" == true ]]; then
    fail "Claude request failed, see $log"; fi
}

commit_push() {  # commit_push <message> <allowed-path-regex>
  g add -A
  local files; files="$(g diff --cached --name-only --no-renames)"
  [[ -n "$files" ]] || return 0
  if grep -Eq '^(factory/|\.github/|\.claude/|\.mcp\.json$|\.gitmodules$|(.*/)?CLAUDE\.md$)' <<<"$files"; then
    fail "stage touched protected files: $(tr '\n' ' ' <<<"$files")"; fi
  if grep -Evq "$2" <<<"$files"; then
    fail "stage touched files outside its scope: $(grep -Ev "$2" <<<"$files" | tr '\n' ' ')"; fi
  g commit -q -m "$1"
  g push -q origin "HEAD:$(g branch --show-current)"
}

ITEM_RE='^- \[ \] \*\*R-[0-9]{3}\*\* '
items() { grep -E "$ITEM_RE" "$WORK/README.md" || true; }

# --- stages -----------------------------------------------------------------
stage_1() {  # roadmap -> README.md
  on_base
  if grep -q 'factory:roadmap:start' "$WORK/README.md"; then put STAGE 2; stage_2; return; fi
  [[ -f "$WORK/docs/ABOUT.md" ]] || fail "docs/ABOUT.md is not on origin/$BASE"
  ask 1-plan.md "Goal: docs/ABOUT.md. Edit: README.md."
  grep -q 'factory:roadmap:start' "$WORK/README.md" && grep -q 'factory:roadmap:end' "$WORK/README.md" || fail "roadmap markers missing"
  (( $(items | wc -l) >= 3 )) || fail "roadmap has fewer than 3 valid items"
  [[ -z "$(items | grep -oE 'R-[0-9]{3}\*\*' | sort | uniq -d)" ]] || fail "roadmap has duplicate ids"
  commit_push "docs: add project roadmap" '^README\.md$'
  put STAGE 2
  if [[ "$PAUSE_AFTER_PLAN" == 1 ]]; then halt "roadmap is ready for your review"; fi
}

stage_2() {  # next roadmap item -> exactly one GitHub issue
  on_base
  local line id n title; line="$(items | head -n1)"
  [[ -n "$line" ]] || { halt "roadmap has no open items left"; return; }
  id="$(grep -oE 'R-[0-9]{3}' <<<"$line" | head -n1)"
  # Reuse a ticket this account already opened, in case a run died half way.
  local me; me="$(github api user --jq .login)"
  n="$(github issue list -R "$REPO" --state open --author "$me" --limit 200 --json number,title \
      --jq "[.[] | select(.title | startswith(\"[$id]\"))][0].number // empty")"
  if [[ -n "$n" && -s "$STATE/ticket.md" && "$(get ID)" == "$id" ]]; then
    say "reusing issue #$n"
  else
    ask 2-ticket.md "Roadmap item: $line
Write the ticket to: .factory/ticket.md"
    [[ -s "$OUT/ticket.md" ]] || fail "no ticket written"
    title="$(head -n1 "$OUT/ticket.md" | sed -E 's/^#+ *//' | cut -c1-120)"
    [[ -n "$title" ]] || fail "ticket has no title"
    tail -n +2 "$OUT/ticket.md" > "$OUT/body.md"
    cp "$OUT/ticket.md" "$STATE/ticket.md"; put ID "$id"
    if [[ -z "$n" ]]; then
      n="$(github issue create -R "$REPO" --title "[$id] $title" --body-file "$OUT/body.md" | grep -oE '[0-9]+$')"
    fi
  fi
  put ISSUE "$n"; put BRANCH "factory/${id,,}-issue-$n"; put PR ""; put STAGE 3
  say "issue #$n for $id"
}

stage_3() {  # ADR on the ticket's branch
  if g rev-parse -q --verify "origin/$(get BRANCH)" >/dev/null; then on_branch
  else on_base; g checkout -q -B "$(get BRANCH)"; fi
  cp "$STATE/ticket.md" "$OUT/ticket.md"
  local id adr; id="$(get ID)"; adr="docs/adr/$id.md"
  ask 3-adr.md "Ticket (issue #$(get ISSUE)): .factory/ticket.md
Write the ADR to: $adr"
  [[ -s "$WORK/$adr" ]] || fail "no ADR written"
  commit_push "docs: ADR for $id (#$(get ISSUE))" '^docs/adr/'
  put STAGE 4
}

stage_4() {  # implementation + PR
  on_branch
  cp "$STATE/ticket.md" "$OUT/ticket.md"
  local id pr title; id="$(get ID)"
  ask 4-implement.md "Ticket: .factory/ticket.md
ADR: docs/adr/$id.md
Write the pull request description to: .factory/pr.md" "Bash(mix *)"
  [[ -s "$OUT/pr.md" ]] || fail "no PR description written"
  commit_push "feat: implement $id (#$(get ISSUE))" '.'
  [[ -n "$(g diff --name-only "origin/$BASE...HEAD" | grep -v '^docs/adr/' || true)" ]] || fail "nothing was implemented"
  printf '\nCloses #%s\n' "$(get ISSUE)" >> "$OUT/pr.md"
  # -R matters: this repository is a fork, and gh would otherwise target the parent.
  pr="$(github pr list -R "$REPO" --head "$(get BRANCH)" --state open --json number --jq '.[0].number // empty')"
  if [[ -z "$pr" ]]; then
    title="[$id] $(head -n1 "$STATE/ticket.md" | sed -E 's/^#+ *//' | cut -c1-120)"
    pr="$(github pr create -R "$REPO" --base "$BASE" --head "$(get BRANCH)" --title "$title" --body-file "$OUT/pr.md" | grep -oE '[0-9]+$')"
  fi
  put PR "$pr"; : > "$STATE/findings"; put STAGE 5
  say "PR #$pr"
}

run_tests() {
  ( cd "$WORK" && export MIX_ENV=test && timeout 20m mix deps.get && timeout 20m mix test ) > "$OUT/test.log" 2>&1
}

stage_5() {  # review in a fresh context, fix, re-test
  on_branch
  g merge -q --no-edit "origin/$BASE" || { g merge --abort; halt "PR #$(get PR) conflicts with $BASE"; return; }
  cp "$STATE/ticket.md" "$OUT/ticket.md"; cp "$STATE/findings" "$OUT/findings.txt" 2>/dev/null || : > "$OUT/findings.txt"
  run_tests || say "tests are red before the review"
  g diff "origin/$BASE...HEAD" > "$OUT/diff.patch"
  ask 5-validate.md "Ticket: .factory/ticket.md
ADR: docs/adr/$(get ID).md
Pull request diff: .factory/diff.patch
Test output: .factory/test.log
Earlier findings, may be empty: .factory/findings.txt
Write the verdict to: .factory/verdict.md" "Bash(mix *)"
  [[ -s "$OUT/verdict.md" ]] || fail "no verdict written"
  commit_push "fix: address validation findings for $(get ID)" '.'
  g push -q origin "HEAD:$(get BRANCH)"       # also pushes a merge of main
  github pr comment "$(get PR)" -R "$REPO" --body-file "$OUT/verdict.md" >/dev/null || true
  local tests=green; run_tests || tests=red
  if [[ $tests == green ]] && [[ "$(head -n1 "$OUT/verdict.md" | tr -d '\r')" == PASS ]]; then put STAGE 6; return; fi
  { cat "$OUT/verdict.md"; echo; tail -n 200 "$OUT/test.log"; } > "$STATE/findings"
  fail "validation not passed (tests $tests)"
}

stage_6() {  # docs + roadmap cleanup, then merge
  on_branch
  local id doc; id="$(get ID)"; doc="docs/implementation-flow/$id.md"
  cp "$STATE/ticket.md" "$OUT/ticket.md"
  g diff "origin/$BASE...HEAD" > "$OUT/diff.patch"
  ask 6-document.md "Ticket: .factory/ticket.md
ADR: docs/adr/$id.md
Pull request diff: .factory/diff.patch
Write the page to: $doc
Link it from: docs/implementation-flow/README.md"
  [[ -s "$WORK/$doc" ]] || fail "no documentation page written"
  sed -i -E "/^- \[ \] \*\*$id\*\* /d" "$WORK/README.md"
  local tex="$WORK/docs/implementation-flow/index.tex"
  if [[ -f "$tex" ]] && ! grep -qF "\\markdownInput{$id.md}" "$tex"; then
    awk -v id="$id" '/^\\end\{document\}/ {print "\\markdownInput{" id ".md}"} {print}' "$tex" > "$OUT/tex" && cat "$OUT/tex" > "$tex"
  fi
  commit_push "docs: document $id and close its roadmap item" '^(README\.md$|docs/implementation-flow/)'
  put STAGE 7; stage_7
}

stage_7() {  # merge gate, spends no Claude request
  local sha runs left="$CI_WAIT" pr; pr="$(get PR)"
  if [[ "$(github pr view "$pr" -R "$REPO" --json state --jq .state)" == MERGED ]]; then next_cycle; return; fi
  sha="$(g rev-parse "origin/$(get BRANCH)")"
  while :; do
    runs="$(github run list -R "$REPO" --commit "$sha" --json databaseId,status,conclusion)"
    if [[ "$(jq length <<<"$runs")" -gt 0 && "$(jq '[.[]|select(.status!="completed")]|length' <<<"$runs")" == 0 ]]; then break; fi
    # CI switched on after the PR was opened: reopening the PR is what starts it.
    if (( left <= CI_WAIT-60 )) && [[ "$(jq length <<<"$runs")" == 0 && "$(get KICKED)" != "$sha" ]]; then
      say "no CI run yet, reopening PR #$pr to start it"
      github pr close "$pr" -R "$REPO" >/dev/null
      sleep 3
      github pr reopen "$pr" -R "$REPO" >/dev/null || { sleep 10; github pr reopen "$pr" -R "$REPO" >/dev/null; } ||
        { halt "PR #$pr was closed to restart CI but could not be reopened. Reopen it by hand"; return; }
      put KICKED "$sha"; left="$CI_WAIT"
    fi
    if (( left <= 0 )); then
      if [[ "$(jq length <<<"$runs")" == 0 ]]; then halt "no CI run for PR #$pr, even after reopening it. Check that Actions is enabled for $REPO and that the PR has no merge conflict"; return; fi
      say "CI still running, merge is retried next tick"; exit "$LATER"
    fi
    sleep 20; left=$((left-20))
  done
  local bad; bad="$(jq -r '[.[]|select(.conclusion|IN("success","skipped","neutral")|not)][0].databaseId // empty' <<<"$runs")"
  if [[ -n "$bad" ]]; then
    { echo "CI failed on $sha:"; github run view "$bad" -R "$REPO" --log-failed | tail -n 200; } > "$STATE/findings" || true
    put STAGE 5; fail "CI is red on PR #$pr, back to validation"
  fi
  github pr merge "$pr" -R "$REPO" --squash --delete-branch --match-head-commit "$sha" >/dev/null
  say "merged PR #$pr"; next_cycle
}
next_cycle() { rm -f "$STATE"/{ID,ISSUE,PR,BRANCH,KICKED,ticket.md,findings}; put STAGE 2; }

# --- commands ---------------------------------------------------------------
tick() {
  exec 9>"$HOME_DIR/lock"; flock -n 9 || { say "previous stage still running"; exit 0; }
  if [[ -f "$STATE/HALT" ]]; then say "halted: $(cat "$STATE/HALT")"; exit 0; fi
  local before rc n; before="$(get STAGE 1)"
  # Stage 7 only waits for CI and merges, so it does not need Claude.
  if [[ "$before" != 7 ]] && ! session_ok; then exit 0; fi
  set +e; ( set -e; need_token; sync_repo; "stage_$before" ); rc=$?; set -e
  if [[ $rc == 0 ]]; then
    # Validation retries keep counting when CI sends a task back from the merge gate.
    if [[ "$before" != 5 ]]; then put ATTEMPTS 0; fi
    say "stage $before ok, next: $(get STAGE 1)"
  elif [[ $rc != "$LATER" ]]; then
    n=$(( $(get ATTEMPTS 0) + 1 )); put ATTEMPTS "$n"; say "stage $before failed ($n/$MAX_ATTEMPTS)"
    if (( n >= MAX_ATTEMPTS )); then
      halt "stage $(get STAGE 1) failed $n times: $(get LAST_ERROR 'see factory.log')"
      if [[ -n "$(get ISSUE)" ]]; then
        github issue comment "$(get ISSUE)" -R "$REPO" --body "The factory stopped on this ticket after $n failed attempts and needs a person." >/dev/null || true
      fi
    fi
  fi
}

doctor() {
  local bad=0
  check() { if eval "$2" >/dev/null 2>&1; then echo "ok    $1"; else echo "MISS  $1"; bad=1; fi; }
  for t in git gh jq claude mix flock timeout; do check "$t is installed" "command -v $t"; done
  check "name and email in .git/config ($NAME <$EMAIL>)" '[[ -n "$NAME" && -n "$EMAIL" ]]'
  local login=""
  if [[ ! "$TOKEN" =~ ^(ghp_|github_pat_) ]]; then
    echo "MISS  GitHub token in .git/config (expected \"token = github_pat_...\" or \"ghp_...\" under [user]; repository checks skipped)"; bad=1
  elif ! login="$(github api user --jq .login 2>/dev/null)"; then
    echo "MISS  GitHub accepts the token (it is wrong, expired or revoked; repository checks skipped)"; bad=1
  else
    echo "ok    GitHub accepts the token (account: $login)"
    check "token can write to $REPO" '[[ "$(github api "repos/$REPO" --jq .permissions.push)" == true ]]'
    check "Issues are enabled" '[[ "$(github api "repos/$REPO" --jq .has_issues)" == true ]]'
    check "a CI workflow is active" 'github workflow list -R "$REPO" --json state --jq ".[].state" | grep -qx active'
  fi
  check "SSH can push" 'git -C "$SRC" push --dry-run origin "origin/$BASE:refs/heads/factory-doctor"'
  check "docs/ABOUT.md is on origin/$BASE" 'git -C "$SRC" fetch -q origin && git -C "$SRC" cat-file -e "origin/$BASE:docs/ABOUT.md"'
  command -v mix >/dev/null || echo "      mix is part of Elixir: see Setup in factory/README.md"
  return $bad
}

status() {
  echo "stage:    $(get STAGE 1)   attempts: $(get ATTEMPTS 0)/$MAX_ATTEMPTS"
  echo "ticket:   $(get ID -)  issue #$(get ISSUE -)  PR #$(get PR -)"
  local u; u="$(session_usage)"
  if [[ -n "$u" ]]; then echo "session:  ${u%% *}% used (waits over ${MAX_SESSION}%), resets ${u#* }"; else echo "session:  unknown"; fi
  if [[ -f "$STATE/HALT" ]]; then echo "HALTED:   $(cat "$STATE/HALT")"; fi
  tail -n 8 "$LOGS/factory.log" 2>/dev/null || true
}

case "${1:-}" in
  tick) tick ;;
  doctor) doctor ;;
  status) status ;;
  pause) halt "paused by hand" ;;
  resume) rm -f "$STATE/HALT" "$STATE/KICKED" "$STATE/WAIT_UNTIL"; put ATTEMPTS 0; say "resumed" ;;
  *) echo "usage: run.sh doctor|tick|status|pause|resume"; exit 2 ;;
esac; exit
