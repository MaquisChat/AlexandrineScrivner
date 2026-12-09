#!/bin/bash
# Waits for the "Mac checks" run of a commit, and reports as soon as each suite (phone, pad) has a
# verdict from ONE of the Macs (the other may still be waiting for a machine). Saves those logs.
# Usage: mac-round.sh WORKTREE_OR_SHA [all]     ("all": wait for every job)
# Logs: $ROUNDS_HOME/rounds/ (default /tmp/scrivner/rounds/)<sha7>-<machine>[-<suite>].log
set -uo pipefail
REPO=MaquisChat/AlexandrineScrivner
S="${ROUNDS_HOME:-${TMPDIR:-/tmp}/scrivner}"
if [ -d "$1" ]; then SHA="$(git -C "$1" rev-parse HEAD)"; else SHA="$1"; fi
WAIT_ALL="${2:-}"
mkdir -p "$S/rounds"
R=""
for _ in $(seq 1 30); do
  R="$(gh api "repos/$REPO/actions/runs?head_sha=$SHA&per_page=10" --jq '.workflow_runs[] | select(.name=="Mac checks") | .id' 2>/dev/null | head -1)"
  [ -n "$R" ] && break
  sleep 10
done
[ -n "$R" ] || { echo "no Mac run found for $SHA"; exit 2; }
echo "run $R"
jobs() {
  gh api "repos/$REPO/actions/runs/$R/jobs?per_page=50" --jq '.jobs[] | select(.name|startswith("mac-build")) | "\(.id)|\(.name)|\(.status)|\(.conclusion)|\(.started_at)|\(.completed_at)"' 2>/dev/null
}
report() {
  jobs | while IFS='|' read -r id name status conclusion started completed; do
    [ "$status" = "completed" ] || continue
    key="$(echo "$name" | sed -n 's/.*(\(.*\)).*/\1/p' | sed 's/, /-/g')"
    log="$S/rounds/${SHA:0:7}-$key.log"
    gh api "repos/$REPO/actions/jobs/$id/logs" > "$log" 2>/dev/null
    echo "=== $key: $conclusion ($started to $completed)"
    grep -E "RESULT:|WALKTHROUGH|WalkthroughTests.*(passed|failed)|error:|SESSION CHECK" "$log" | grep -v "BEGIN SCREEN\|ScrivnerCoreTests\." | sed 's/^[0-9T:.-]*Z //' | cut -c1-460 | tail -45
    echo "log: $log"
  done
}
while true; do
  now="$(jobs)"
  if [ -n "$now" ]; then
    pending="$(echo "$now" | grep -c "|queued|\||in_progress|\||waiting|\||pending|" || true)"
    # A suite has a verdict when one of its jobs has completed with success or failure.
    waiting_suites=0
    for suite in phone pad; do
      if [ "$suite" = "pad" ]; then mine="$(echo "$now" | grep ", pad)" || true)"; else mine="$(echo "$now" | grep -v ", pad)" || true)"; fi
      [ -n "$mine" ] || continue
      echo "$mine" | grep -q "|completed|success|\||completed|failure|" || waiting_suites=$((waiting_suites + 1))
    done
    if [ "$pending" = "0" ] || { [ -z "$WAIT_ALL" ] && [ "$waiting_suites" = "0" ]; }; then break; fi
  fi
  sleep 25
done
report
echo "others: $(jobs | awk -F'|' '{print $2 ": " $3 " " $4}' | tr '\n' ';')"
