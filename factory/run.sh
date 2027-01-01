#!/usr/bin/env bash
# AI factory: one call to `tick` = one stage = at most one Claude Code request.
# Usage: bash factory/run.sh doctor|tick|status|pause|resume|hint "text"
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
MAX_WEEK="${FACTORY_MAX_WEEK:-80}"             # % of the weekly Claude limit; 100 = no check
MODEL="${FACTORY_MODEL:-}"                    # empty = your Claude Code default
MAX_TURNS="${FACTORY_MAX_TURNS:-200}"
MAX_CONTINUES="${FACTORY_MAX_CONTINUES:-3}"   # how often one stage may be continued
STAGE_TIMEOUT="${FACTORY_STAGE_TIMEOUT:-45m}"
CI_WAIT="${FACTORY_CI_WAIT:-480}"             # seconds to wait for CI per tick
PAUSE_AFTER_PLAN="${FACTORY_PAUSE_AFTER_PLAN:-0}"
MAX_CI_FIXES="${FACTORY_MAX_CI_FIXES:-6}"     # how often platform checks may send a task back
QUEUE_WAIT="${FACTORY_QUEUE_WAIT:-15}"         # minutes a platform job may wait for a machine at GitHub
USE_PHONE="${FACTORY_USE_PHONE:-0}"           # 1 = tests may use a connected Android phone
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
  local dir; for dir in /.factory/ /ci/output/; do
    grep -qx "$dir" "$WORK/.git/info/exclude" || echo "$dir" >> "$WORK/.git/info/exclude"
  done
  g fetch -q --prune origin
  g reset -q --hard; g clean -qfd
  rm -rf "$OUT"; mkdir -p "$OUT"
}
on_base()   { g checkout -q -B "$BASE" "origin/$BASE"; }
on_branch() { g checkout -q -B "$(get BRANCH)" "origin/$(get BRANCH)"; }

# --- Claude plan limits -----------------------------------------------------
# Current figures, your own Claude Code and claude.ai use included. Costs no tokens.
usage_text() {
  (cd "$HOME_DIR" && timeout 60 claude -p "/usage" --output-format json --setting-sources user \
    --strict-mcp-config --no-session-persistence 2>/dev/null </dev/null | jq -r '.result // empty' 2>/dev/null) || true
}
# usage_of <usage text> <line label> <state key>
# Prints "<percent> <reset text>" for one limit, or nothing if it is unknown.
usage_of() {
  local line pct at; line="$(grep -iE "^ *$2: *[0-9.]+% used" <<<"$1" | head -n1 || true)"
  if [[ -n "$line" ]]; then
    pct="$(sed -E 's/^[^:]*: *([0-9]+).*/\1/' <<<"$line")"
    echo "$pct $(sed -nE 's/.*resets (.*)$/\1/p' <<<"$line")"; return
  fi
  # Fallback: what the last factory request reported, until that limit resets.
  read -r pct at <<<"$(get "$3")" || true
  if [[ "$pct" =~ ^[0-9]+$ && "$at" =~ ^[0-9]+$ ]] && (( at > $(date +%s) )); then
    echo "$pct $(date -d "@$at" '+%F %H:%M')"
  fi
}
session_usage() { usage_of "$1" 'Current session' SESSION; }
week_usage()    { usage_of "$1" 'Current week \(all models\)' WEEK; }
under_limit() {  # under_limit <name> <maximum> <usage>
  local pct reset; (( $2 < 100 )) || return 0
  read -r pct reset <<<"$3" || true
  if [[ -z "$pct" ]]; then say "$1 usage is unknown, continuing"; return 0; fi
  if (( pct > $2 )); then say "$1 limit is ${pct}% used (over $2%), waiting for the reset: ${reset:-time unknown}"; return 1; fi
}
limits_ok() {
  local now until text; now=$(date +%s); until="$(get WAIT_UNTIL 0)"
  if (( until > now )); then say "Claude limit reached, waiting until $(date -d "@$until" '+%F %H:%M')"; return 1; fi
  (( MAX_SESSION < 100 || MAX_WEEK < 100 )) || return 0
  text="$(usage_text)"
  under_limit weekly "$MAX_WEEK" "$(week_usage "$text")" && under_limit session "$MAX_SESSION" "$(session_usage "$text")"
}
# Remember the limits that a request reported. Returns 1 if it was refused by a limit.
note_limits() {
  local info; info="$(jq -Rc 'fromjson? | select(.type=="rate_limit_event") | .rate_limit_info' "$1" 2>/dev/null | tail -n1)"
  [[ -n "$info" ]] || return 0
  local pair w v
  for pair in five_hour:SESSION seven_day:WEEK; do
    w="${pair%:*}"
    v="$(jq -r --arg w "$w" '.unifiedWindows[$w] // empty | "\(.utilization*100|floor) \(.resetsAt|floor)"' <<<"$info" 2>/dev/null || true)"
    if [[ -n "$v" ]]; then put "${pair#*:}" "$v"; fi
  done
  local at; at="$(jq -r 'select(.status=="rejected" and .isUsingOverage!=true) | .resetsAt // empty | floor' <<<"$info" 2>/dev/null || true)"
  if [[ -n "$at" ]] && (( at > $(date +%s) )); then put WAIT_UNTIL "$at"; return 1; fi
}

# --- interrupted requests ---------------------------------------------------
# A request that ran out of turns, time or plan limit keeps its files and its
# Claude session, and the next tick continues it instead of starting over.
WIP="$STATE/wip"
last_result() { jq -Rr 'fromjson? | select(.type=="result") | .subtype' "$1" 2>/dev/null | tail -n1; }
drop_wip() { rm -rf "$WIP"; }
save_wip() {  # save_wip <prompt-file> <log>
  local n sid; n="$(cat "$WIP/count" 2>/dev/null || echo 0)"
  sid="$(jq -Rr 'fromjson? | .session_id // empty' "$2" 2>/dev/null | tail -n1)"
  [[ -n "$sid" ]] || return 1
  rm -rf "$WIP"; mkdir -p "$WIP"
  g add -A; g diff --cached --binary HEAD > "$WIP/patch"
  cp -R "$OUT" "$WIP/out"
  printf '%s' "$n" > "$WIP/count"; printf '%s' "$sid" > "$WIP/session"
  printf '%s' "$1 $(get BRANCH)" > "$WIP/for"
}
restore_wip() {  # restore_wip <prompt-file>: 0 if there is work to continue
  [[ -s "$WIP/session" && "$(cat "$WIP/for")" == "$1 $(get BRANCH)" ]] || { drop_wip; return 1; }
  if [[ -s "$WIP/patch" ]] && ! g apply --index --3way "$WIP/patch" 2>/dev/null; then
    say "saved work no longer applies, starting the stage again"
    g reset -q --hard; g clean -qfd; drop_wip; return 1
  fi
  cp -R "$WIP/out/." "$OUT/"
}
adopt_wip() {  # keep the work of a request that this script did not live to see end
  local log prompt; [[ -d "$OUT" ]] || return 0
  log="$(find "$LOGS" -name '*.jsonl' | sort | tail -n1)"
  [[ -n "$log" && "$log" != "$(get HANDLED)" ]] || return 0
  prompt="$(basename "$log" .jsonl | cut -d- -f3-).md"
  [[ "$prompt" == "$(get STAGE 1)-"* && "$(g branch --show-current)" == "$(get BRANCH "$BASE")" ]] || return 0
  [[ "$(jq -Rr 'fromjson? | select(.type=="result") | .is_error' "$log" | tail -n1)" != false ]] || return 0
  if save_wip "$prompt" "$log"; then say "found unfinished work of $prompt, continuing it"; fi
  put HANDLED "$log"
}
interrupted() {  # interrupted <reason> <prompt-file> <log> <1 = counts as a continuation>
  local n; save_wip "$2" "$3" || fail "$1, and there is no session to continue, see $3"
  n=$(( $(cat "$WIP/count") + $4 )); printf '%s' "$n" > "$WIP/count"
  if (( n > MAX_CONTINUES )); then drop_wip; fail "$1, still not finished after $MAX_CONTINUES continuations, see $3"; fi
  say "$1, the work is kept and the next tick continues it"; exit "$LATER"
}

# --- what this machine can check --------------------------------------------
# Windows open on a virtual display, so they never appear on your desktop.
SCREEN=(env)
if command -v xvfb-run >/dev/null; then
  SCREEN=(env -u WAYLAND_DISPLAY GDK_BACKEND=x11 xvfb-run -a -s "-screen 0 1280x1024x24")
fi
for sdk in "${ANDROID_HOME:-}" "$HOME/Android/Sdk"; do
  if [[ -n "$sdk" && -d "$sdk" ]]; then export ANDROID_HOME="$sdk" PATH="$PATH:$sdk/platform-tools:$sdk/emulator"; break; fi
done
phones() { adb devices 2>/dev/null | awk 'NR>1 && $2=="device" && $1 !~ /^emulator-/ {print $1}'; }
adb_allowed() { command -v adb >/dev/null && { [[ "$USE_PHONE" == 1 ]] || [[ -z "$(phones)" ]]; }; }
webview_ok() {  # opens a real window with a WebView, because loading the module proves nothing
  # The answer goes to a file and Erlang is killed right after it, because
  # Erlang can hang or crash while it closes a WebView.
  local mark ok=1; mark="$(mktemp)"
  MARK="$mark" "${SCREEN[@]}" timeout -s KILL 20 elixir -e '
    f = :wxFrame.new(:wx.new(), -1, ~c"factory")
    :wxWebView.new(f, -1, [{:url, ~c"about:blank"}])
    File.write!(System.fetch_env!("MARK"), "ok")
    System.cmd("kill", ["-9", System.pid()])' </dev/null >/dev/null 2>&1 || true
  if [[ -s "$mark" ]]; then ok=0; fi
  rm -f "$mark"; return "$ok"
}
has() { if command -v "$1" >/dev/null; then echo "yes"; else echo "no"; fi; }
machine_report() {
  local os; os="$(. /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-Linux}")"
  echo "# What this machine can check"; echo
  echo "- System: $os, $(uname -m). It is not Windows or macOS."
  echo "- Virtual display for windows and browsers: $(has xvfb-run)"
  if webview_ok; then echo "- Erlang desktop window with a WebView: yes"
  else echo "- Erlang desktop window with a WebView: no (needs the packages erlang-wx and xvfb)"; fi
  if ! command -v adb >/dev/null; then echo "- Android: no SDK"
  elif ! adb_allowed; then echo "- Android: a phone is connected but must not be used (the owner can allow it with FACTORY_USE_PHONE=1)"
  else
    echo "- Android emulators: $(emulator -list-avds 2>/dev/null | grep -v '^INFO' | paste -sd, - | sed 's/^$/none/'), acceleration: $([[ -w /dev/kvm ]] && echo yes || echo no)"
    echo "- Android phone: $(phones | paste -sd, - | sed 's/^$/none/')"
  fi
  echo "- Browsers: Chrome or Chromium $( { command -v google-chrome || command -v chromium || command -v chromium-browser; } >/dev/null && echo yes || echo no), Firefox $(has firefox)"
  echo "- Node: $(has node), Flatpak: $(has flatpak), Snapcraft: $(has snapcraft)"
}
# The commands that stages 4 and 5 may run besides editing files.
device_tools() {
  TOOLS=("Bash(mix *)" "Bash(xvfb-run -a mix *)" "Bash(xvfb-run mix *)" "Bash(bash ci/platform/*)" "Bash(./gradlew *)" "Bash(native/android/gradlew *)")
  if adb_allowed; then TOOLS+=("Bash(adb *)" "Bash(emulator *)"); fi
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
  local text; text="$(cat "$PROMPTS/common.md" "$PROMPTS/$prompt"; printf '\n## Inputs\n\n%s\n' "$inputs")"
  if restore_wip "$prompt"; then
    args+=(--resume "$(cat "$WIP/session")")
    text="You were interrupted before this stage was finished. Your changes are still in the working tree. Continue from where you stopped, do not start again, and finish everything the stage asks for, including the files it must write.

$inputs"
    say "Claude request: $prompt (continued)"
  else
    say "Claude request: $prompt"
  fi
  printf '%s\n' "$text" |
    ( cd "$WORK" && env -u GH_TOKEN -u GITHUB_TOKEN "${SCREEN[@]}" timeout -k 30 "$STAGE_TIMEOUT" claude "${args[@]}" ) > "$log" 2>&1 || rc=$?
  put HANDLED "$log"
  if ! note_limits "$log"; then interrupted "Claude limit reached" "$prompt" "$log" 0; fi
  if [[ $rc == 124 || $rc == 137 ]]; then interrupted "stage ran longer than $STAGE_TIMEOUT" "$prompt" "$log" 1; fi
  if [[ "$(last_result "$log")" == error_max_turns ]]; then interrupted "stage used all $MAX_TURNS turns" "$prompt" "$log" 1; fi
  if [[ $rc != 0 && -z "$(last_result "$log")" ]] && grep -q '"session_id"' "$log"; then
    interrupted "Claude was cut off" "$prompt" "$log" 1; fi
  drop_wip
  if [[ $rc != 0 ]] || [[ "$(jq -Rr 'fromjson? | select(.type=="result") | .is_error' "$log" | tail -n1)" == true ]]; then
    fail "Claude request failed, see $log"; fi
}

commit_push() {  # commit_push <message> <allowed-path-regex>
  g add -A
  local files; files="$(g diff --cached --name-only --no-renames)"
  [[ -n "$files" ]] || return 0
  if grep -Eq '^(factory/|\.github/|\.claude/|\.mcp\.json$|\.gitmodules$|ci/platform/run\.sh$|(.*/)?CLAUDE\.md$)' <<<"$files"; then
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
  local id pr title TOOLS; id="$(get ID)"
  machine_report > "$OUT/machine.md"; device_tools
  ask 4-implement.md "Ticket: .factory/ticket.md
ADR: docs/adr/$id.md
What this machine can check: .factory/machine.md
Write the pull request description to: .factory/pr.md" "${TOOLS[@]}"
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
  ( cd "$WORK" && export MIX_ENV=test && timeout -k 30 20m mix deps.get && "${SCREEN[@]}" timeout -k 30 20m mix test ) > "$OUT/test.log" 2>&1
}

stage_5() {  # review in a fresh context, fix, re-test
  on_branch
  g merge -q --no-edit "origin/$BASE" || { g merge --abort; halt "PR #$(get PR) conflicts with $BASE"; return; }
  cp "$STATE/ticket.md" "$OUT/ticket.md"; cp "$STATE/findings" "$OUT/findings.txt" 2>/dev/null || : > "$OUT/findings.txt"
  if [[ -s "$STATE/hint" ]]; then { echo; echo "## Hints from the owner. Check them first"; cat "$STATE/hint"; } >> "$OUT/findings.txt"; fi
  run_tests || say "tests are red before the review"
  g diff "origin/$BASE...HEAD" > "$OUT/diff.patch"
  local TOOLS verdict; machine_report > "$OUT/machine.md"; device_tools
  ask 5-validate.md "Ticket: .factory/ticket.md
ADR: docs/adr/$(get ID).md
Pull request diff: .factory/diff.patch
Test output: .factory/test.log
What this machine can check: .factory/machine.md
Earlier findings, may be empty: .factory/findings.txt
Write the verdict to: .factory/verdict.md" "${TOOLS[@]}"
  [[ -s "$OUT/verdict.md" ]] || fail "no verdict written"
  commit_push "fix: address validation findings for $(get ID)" '.'
  g push -q origin "HEAD:$(get BRANCH)"       # also pushes a merge of main
  github pr comment "$(get PR)" -R "$REPO" --body-file "$OUT/verdict.md" >/dev/null || true
  local tests=green; run_tests || tests=red
  verdict="$(head -n1 "$OUT/verdict.md" | tr -d '\r')"
  if [[ $tests == green && "$verdict" == PASS ]]; then
    if [[ -n "$(platform_checks)" ]]; then put STAGE 5ci; stage_5ci; else put STAGE 6; fi
    return
  fi
  { cat "$OUT/verdict.md"; echo; tail -n 200 "$OUT/test.log"; } > "$STATE/findings"
  # Trying again cannot change what neither this machine nor CI can check.
  if [[ $tests == green && "$verdict" == BLOCKED ]]; then
    halt "PR #$(get PR) needs a person: $(awk 'NR>1 && NF {print substr($0,1,300); exit}' "$OUT/verdict.md")"; return
  fi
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

# Waits for the CI runs of the branch and sorts the result:
#   BAD      runs with a job that failed or hung
#   RERUN    runs with a job that has no result, but is needed
#   SKIPPED  platforms without a result that this PR can do without
# Returns 1 after a halt. Leaves the tick when CI needs more time.
wait_for_ci() {
  local pr sha="$1" left="$CI_WAIT" count; pr="$(get PR)"
  while :; do
    # Only the newest run of each workflow counts.
    RUNS="$(github run list -R "$REPO" --commit "$sha" --json databaseId,status,conclusion,workflowName,startedAt |
      jq 'group_by(.workflowName)|map(max_by(.databaseId))')"
    count="$(jq length <<<"$RUNS")"
    if (( count > 0 )) && ci_settled; then break; fi
    # CI switched on after the PR was opened: reopening the PR is what starts it.
    if (( left <= CI_WAIT-60 && count == 0 )) && [[ "$(get KICKED)" != "$sha" ]]; then
      say "no CI run yet, reopening PR #$pr to start it"
      github pr close "$pr" -R "$REPO" >/dev/null
      sleep 3
      github pr reopen "$pr" -R "$REPO" >/dev/null || { sleep 10; github pr reopen "$pr" -R "$REPO" >/dev/null; } ||
        { halt "PR #$pr was closed to restart CI but could not be reopened. Reopen it by hand"; return 1; }
      put KICKED "$sha"; left="$CI_WAIT"
    fi
    if (( left <= 0 )); then
      if (( count == 0 )); then halt "no CI run for PR #$pr, even after reopening it. Check that Actions is enabled for $REPO and that the PR has no merge conflict"; return 1; fi
      say "CI still running, checked again next tick"; exit "$LATER"
    fi
    sleep 20; left=$((left-20))
  done
  sort_ci
  if [[ -n "$(platform_checks)" && $PLATFORM_RUN == 0 ]]; then
    halt "PR #$pr has platform checks, but the workflow \"Platform Checks\" did not run. Is .github/workflows/platform-checks.yml on $BASE?"; return 1
  fi
  if [[ -n "$SKIPPED" ]]; then say "no result for$SKIPPED (no machine at GitHub, or cancelled), going on without"; fi
}
is_platform_run() { [[ "${1,,}" == "platform checks" ]]; }
# Prints "<id> <result> <name>" for each job of a run. A job without a result is
# "absent": it never got a machine, or someone cancelled it. One that was
# cancelled after almost an hour hung until its time limit, so it failed.
jobs_of() {
  github run view "$1" -R "$REPO" --json jobs --jq '.jobs[] | [.databaseId, (
    if .status != "completed" then (if (.status|IN("queued","waiting","pending","requested")) then "queued" else "running" end)
    elif .conclusion == "success" then "passed"
    elif (.conclusion|IN("skipped","neutral")) then "skipped"
    elif (.steps|length) == 0 then "absent"
    elif .conclusion == "cancelled" and ((.completedAt|fromdateiso8601) - (.startedAt|fromdateiso8601)) < 3480 then "absent"
    else "failed" end), .name] | @tsv'
}
# A platform may be missing unless this PR adds or changes a check for it.
can_skip() {  # can_skip <workflow> <job name>
  is_platform_run "$1" && [[ "$2" == "Check "* ]] &&
    g diff --quiet "origin/$BASE...origin/$(get BRANCH)" -- "ci/platform/${2#Check }"
}
ci_settled() {  # everything is finished, except platform jobs that only wait for a machine
  local id workflow started result name
  while IFS=$'\t' read -r id workflow started; do
    is_platform_run "$workflow" || return 1
    (( $(date +%s) - $(date -d "$started" +%s) >= QUEUE_WAIT*60 )) || return 1
    while IFS=$'\t' read -r _ result name; do
      if [[ "$result" == running ]]; then return 1; fi
      if [[ "$result" == queued ]] && ! can_skip "$workflow" "$name"; then return 1; fi
    done < <(jobs_of "$id")
  done < <(jq -r '.[]|select(.status!="completed")|[.databaseId,.workflowName,.startedAt]|@tsv' <<<"$RUNS")
}
sort_ci() {
  local id workflow conclusion result name bad rerun jobs passed
  BAD="" RERUN="" SKIPPED="" PLATFORM_RUN=0
  while IFS=$'\t' read -r id workflow conclusion; do
    if is_platform_run "$workflow"; then PLATFORM_RUN=1; fi
    if [[ "$conclusion" == success ]]; then continue; fi
    bad=0 rerun=0 jobs=0 passed=0
    while IFS=$'\t' read -r _ result name; do
      jobs=1
      case "$result" in
        failed) bad=1 ;;
        passed) if [[ "$name" == "Check "* ]]; then passed=1; fi ;;
        absent | queued) if can_skip "$workflow" "$name"; then SKIPPED+=" ${name#Check }"; else rerun=1; fi ;;
      esac
    done < <(jobs_of "$id")
    # At least one platform must have passed: without any, nothing was checked.
    if is_platform_run "$workflow" && [[ $bad == 0 && $passed == 0 ]]; then rerun=1; fi
    if [[ $bad == 1 || $jobs == 0 ]]; then BAD+=" $id"; elif [[ $rerun == 1 ]]; then RERUN+=" $id"; fi
  done < <(jq -r '.[]|select(.conclusion|IN("skipped","neutral")|not)|[.databaseId,.workflowName,(if .conclusion=="" then "none" else .conclusion end)]|@tsv' <<<"$RUNS")
}
platform_checks() { g ls-tree -r --name-only "origin/$(get BRANCH)" -- ci/platform | grep -E '^ci/platform/(linux|windows|macos|android|ios)/[^/]+\.sh$' || true; }
# The end of each platform script that failed, or else the end of the whole job.
# Without the tests that were left out, which would fill the whole excerpt.
job_log() {
  github run view -R "$REPO" --job "$1" --log | cut -f3- | sed -E 's/^[^ ]*T[0-9:.]+Z //' | tr -d '\r' |
    awk '/\(excluded\)/ {held=0; next} held {print line} {line=$0; held=1} END {if (held) print line}' | cat -s |
    awk '{all[NR]=$0}
      /^=== ci\// {start=NR}
      /^=== FAILED: / {found=1; from=(NR-180>start ? NR-180 : start); for (i=from; i<=NR; i++) print all[i]; print ""}
      END {if (!found) for (i=(NR>200 ? NR-199 : 1); i<=NR; i++) print all[i]}'
}
ci_round() {  # counts the rounds of CI, halts after too many
  local n=$(( $(get CI_FIXES 0) + 1 )); put CI_FIXES "$n"; ROUND="$n/$MAX_CI_FIXES"
  if (( n >= MAX_CI_FIXES )); then halt "$1 after $n rounds"; return 1; fi
}
ci_rerun() {  # a job that is needed has no result, which says nothing about the code
  local run ROUND; ci_round "a job of PR #$(get PR) that is needed still has no result" || return 0
  for run in $RERUN; do
    github run rerun "$run" -R "$REPO" --failed >/dev/null || { halt "a job of PR #$(get PR) has no result and could not be started again. Open the run and choose \"Re-run failed jobs\", then resume"; return; }
  done
  say "a job of PR #$(get PR) that is needed has no result, started it again ($ROUND)"
}
ci_failed() {  # hands the logs to stage 5; gives up after too many rounds
  local run id result name ROUND
  { echo "CI did not pass on $1. The checks on other platforms are the scripts in ci/platform/."
    for run in $BAD; do
      while IFS=$'\t' read -r id result name; do
        case "$result" in
          failed) echo; echo "## $name: failed"
            echo "If the log ends without an error, the job hung until its time limit. The last lines show where."
            job_log "$id" || true ;;
          absent | queued) echo; echo "## $name: no result"; echo "GitHub had no machine for it, or it was cancelled by hand. This says nothing about the code." ;;
        esac
      done < <(jobs_of "$run")
    done
  } > "$STATE/findings"
  put STAGE 5; ci_round "CI is still red on PR #$(get PR)" || return 0
  say "CI is red on PR #$(get PR), back to validation ($ROUND)"
}

stage_5ci() {  # platform checks in GitHub Actions, spends no Claude request
  local sha RUNS BAD RERUN SKIPPED PLATFORM_RUN; g fetch -q origin; sha="$(g rev-parse "origin/$(get BRANCH)")"
  say "waiting for the platform checks of PR #$(get PR): $(platform_checks | cut -d/ -f3 | sort -u | paste -sd, -)"
  wait_for_ci "$sha" || return 0
  if [[ -n "$BAD" ]]; then ci_failed "$sha"; return; fi
  if [[ -n "$RERUN" ]]; then ci_rerun; return; fi
  say "platform checks passed"; put STAGE 6
}

stage_7() {  # merge gate, spends no Claude request
  local sha pr RUNS BAD RERUN SKIPPED PLATFORM_RUN; pr="$(get PR)"
  if [[ "$(github pr view "$pr" -R "$REPO" --json state --jq .state)" == MERGED ]]; then next_cycle; return; fi
  sha="$(g rev-parse "origin/$(get BRANCH)")"
  wait_for_ci "$sha" || return 0
  if [[ -n "$BAD" ]]; then ci_failed "$sha"; return; fi
  if [[ -n "$RERUN" ]]; then ci_rerun; return; fi
  github pr merge "$pr" -R "$REPO" --squash --delete-branch --match-head-commit "$sha" >/dev/null
  if [[ -n "$SKIPPED" ]]; then
    github pr comment "$pr" -R "$REPO" --body "Merged without a platform check on:$SKIPPED. GitHub had no machine for it, or the job was cancelled. This PR changes no check for that platform. The push to \`$BASE\` runs all platform checks again." >/dev/null || true
  fi
  say "merged PR #$pr"; next_cycle
}
next_cycle() { rm -f "$STATE"/{ID,ISSUE,PR,BRANCH,KICKED,CI_FIXES,ticket.md,findings,hint}; drop_wip; put STAGE 2; }

# --- commands ---------------------------------------------------------------
tick() {
  exec 9>"$HOME_DIR/lock"; flock -n 9 || { say "previous stage still running"; exit 0; }
  if [[ -f "$STATE/HALT" ]]; then say "halted: $(cat "$STATE/HALT")"; exit 0; fi
  local before rc n; before="$(get STAGE 1)"
  # Stages 5ci and 7 only wait for CI and merge, so they do not need Claude.
  if [[ "$before" != 7 && "$before" != 5ci ]] && ! limits_ok; then exit 0; fi
  set +e; ( set -e; need_token; adopt_wip; sync_repo; "stage_$before" ); rc=$?; set -e
  if [[ $rc == 0 ]]; then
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
  check "the platform checks workflow is on origin/$BASE" 'git -C "$SRC" cat-file -e "origin/$BASE:.github/workflows/platform-checks.yml"'
  echo; machine_report; echo
  command -v mix >/dev/null || echo "      mix is part of Elixir: see Setup in factory/README.md"
  return $bad
}

status() {
  echo "stage:    $(get STAGE 1)   attempts: $(get ATTEMPTS 0)/$MAX_ATTEMPTS"
  echo "ticket:   $(get ID -)  issue #$(get ISSUE -)  PR #$(get PR -)"
  local text; text="$(usage_text)"
  show() { if [[ -n "$3" ]]; then echo "$1 ${3%% *}% used (waits over $2%), resets ${3#* }"; else echo "$1 unknown"; fi; }
  show "session: " "$MAX_SESSION" "$(session_usage "$text")"
  show "week:    " "$MAX_WEEK" "$(week_usage "$text")"
  if [[ -f "$STATE/HALT" ]]; then echo "HALTED:   $(cat "$STATE/HALT")"; fi
  tail -n 8 "$LOGS/factory.log" 2>/dev/null || true
}

case "${1:-}" in
  tick) tick ;;
  doctor) doctor ;;
  status) status ;;
  pause) halt "paused by hand" ;;
  hint)
    if [[ -n "${2:-}" ]]; then echo "- $2" >> "$STATE/hint"; say "hint saved for the next validation of $(get ID 'the current ticket')"; else cat "$STATE/hint" 2>/dev/null || echo "no hints"; fi ;;
  resume) rm -f "$STATE/HALT" "$STATE/KICKED" "$STATE/WAIT_UNTIL" "$STATE/CI_FIXES"; put ATTEMPTS 0; say "resumed" ;;
  *) echo "usage: run.sh doctor|tick|status|pause|resume|hint \"text\""; exit 2 ;;
esac; exit
