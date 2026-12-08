#!/bin/bash
# Builds the app for the simulator, walks through it the way a person would (the UI tests in
# App/UITests), and saves a picture of each screen to build/screenshots/.
#
#   tools/mac-walkthrough.sh
#
# Runs on a Mac. The simulated phone is "iPhone 17 Pro" unless SCRIVNER_SIMULATOR names another.
# SCRIVNER_WALKS="test3AWholeSession test4LargestTextInTheDark" runs only those walks; without it
# every walk runs. With only some walks run, a session folder may not have been left behind, and
# that is then not counted as a failure.
# The log is saved to build/logs/walkthrough-<time>.log, scrubbed like the other logs.
# The session folders the app wrote in the simulator are copied to build/walkthrough-sessions/ and
# checked with scrivner-check: what the app writes must be a session folder the checker accepts.
# In the simulator the app keeps a record of what it did (App/Sources/Trace.swift). With
# SCRIVNER_PRINT_SCREENSHOTS=1 that record is printed, and after a failure so is everything else
# that says why: each step the walk took with its time, the files the app wrote, where the app
# was stuck if it stopped answering, and any crash report.
# Last line: "WALKTHROUGH OK (<n> screenshots; <p> photos and <c> clips looked inside)" or
# "WALKTHROUGH FAILED: <why>, log: <path>".
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
# shellcheck source=tools/mac-lib.sh
. tools/mac-lib.sh
use_installed_xcode

mkdir -p build/logs
LOG="build/logs/walkthrough-$(date +%Y%m%d-%H%M%S).log"
DEVICE="${SCRIVNER_SIMULATOR:-iPhone 17 Pro}"
RESULT="build/walkthrough.xcresult"

# A Mac hosted by GitHub sometimes takes what this script prints at only ten lines a second, and
# ends the step five seconds after the script ends: whatever it has not taken by then (up to
# 64 KB, some 2,000 short lines) is lost, the last line with it. So the script waits there
# before its last line, once the walks have run and there is that much to lose.
walks_ran=0
let_the_log_catch_up() {
  [ -z "${GITHUB_ACTIONS:-}" ] || [ "$walks_ran" != "1" ] || sleep 240
}

fail() {
  let_the_log_catch_up
  echo "WALKTHROUGH FAILED: $1, log: $LOG"
  exit 1
}

[ -x .tools/xcodegen/bin/xcodegen ] || fail "XcodeGen is missing; run tools/mac-bootstrap.sh first"
[ -f App/Local.xcconfig ] || cp spike/Local.xcconfig App/Local.xcconfig 2>/dev/null \
  || fail "App/Local.xcconfig is missing; run tools/mac-bootstrap.sh first"

echo "== app project generation" | tee -a "$LOG"
(cd App && ../.tools/xcodegen/bin/xcodegen generate) 2>&1 | scrub | tee -a "$LOG"
[ "${PIPESTATUS[0]}" -eq 0 ] || fail "the app's project could not be generated"

# The newest simulator of that name, by its own identifier, so that the same one can be asked
# afterwards for the files the app wrote.
SIMULATOR="$(xcrun simctl list devices available -j 2>>"$LOG" | /usr/bin/python3 -c '
import json, re, sys
want = sys.argv[1]
found = []
for runtime, devices in json.load(sys.stdin).get("devices", {}).items():
    version = re.search(r"iOS-(\d+)-(\d+)", runtime)
    if not version:
        continue
    for device in devices:
        if device.get("name") == want and device.get("isAvailable", True):
            found.append(((int(version.group(1)), int(version.group(2))), device["udid"]))
print(sorted(found)[-1][1] if found else "")
' "$DEVICE")"
[ -n "$SIMULATOR" ] || fail "there is no simulator called $DEVICE"
xcrun simctl boot "$SIMULATOR" >>"$LOG" 2>&1 || true        # already booted is fine
xcrun simctl bootstatus "$SIMULATOR" -b >>"$LOG" 2>&1 || fail "the simulator did not start"

bundle="$(awk -F'= *' '/^BUNDLE_ID_PREFIX/ { print $2; exit }' App/Local.xcconfig).scrivner"

# Where the app keeps its files in the simulator, or nothing if it is not installed yet.
app_files() {
  xcrun simctl get_app_container "$SIMULATOR" "$bundle" data 2>/dev/null
}

# While the walks run: when the app's own record says its main thread has stopped answering, a
# sample of the app is taken (three at most), which shows where it is stuck.
watch_for_a_hang() {
  local taken=0 said files pid
  while sleep 4; do
    files="$(app_files)" || continue
    said="$(grep -c "main thread has not answered" "$files/Library/Caches/walk-trace.txt" 2>/dev/null || true)"
    if [ "${said:-0}" -gt "$taken" ] && [ "$taken" -lt 3 ]; then
      taken=$((taken + 1))
      pid="$(pgrep -x Scrivner | head -1)"
      [ -n "$pid" ] && sample "$pid" 2 -file "build/logs/hang-sample-$taken.txt" >/dev/null 2>&1
    fi
  done
}

# Everything that says why a walk failed, printed where it can be read back out of a log.
say_why() {
  local files
  echo "== each step the walks took" | tee -a "$LOG"
  grep -E "^ +t = |^Test Case|error:" "$LOG" | cut -c1-240 | tail -n 2500
  files="$(app_files)" || true
  echo "== the files the app wrote (sizes in bytes)" | tee -a "$LOG"
  if [ -n "${files:-}" ] && [ -d "$files/Documents/Sessions" ]; then
    (cd "$files/Documents/Sessions" && find . -type f -exec stat -f '%z %N' {} + 2>/dev/null | sort -k2) | scrub | tee -a "$LOG"
  else
    echo "(none could be found)" | tee -a "$LOG"
  fi
  for sample_file in build/logs/hang-sample-*.txt; do
    [ -f "$sample_file" ] || continue
    echo "== where the app was when it stopped answering ($(basename "$sample_file"))" | tee -a "$LOG"
    head -n 140 "$sample_file" | cut -c1-260 | scrub
  done
  echo "== crash reports" | tee -a "$LOG"
  local found=0
  for report in "$HOME"/Library/Logs/DiagnosticReports/Scrivner*; do
    [ -f "$report" ] || continue
    found=1
    echo "-- $(basename "$report")"
    head -c 9000 "$report" | scrub
    echo
  done
  [ "$found" = "1" ] || echo "(none)"
  echo "== what the system logged about the app (errors and faults)" | tee -a "$LOG"
  xcrun simctl spawn "$SIMULATOR" log show --last 25m --style compact \
    --predicate 'process == "Scrivner" AND (messageType == error OR messageType == fault)' 2>/dev/null \
    | cut -c1-300 | scrub | tail -n 120
}

# The app's own record of what it did, when it is asked for.
print_trace() {
  local files
  [ "${SCRIVNER_PRINT_SCREENSHOTS:-0}" = "1" ] || [ "${1:-}" = "always" ] || return 0
  files="$(app_files)" || return 0
  [ -f "$files/Library/Caches/walk-trace.txt" ] || return 0
  echo "== the app's own record of what it did" | tee -a "$LOG"
  tail -n 600 "$files/Library/Caches/walk-trace.txt" | cut -c1-300 | scrub
}

# Which walks: all of them, or the ones named in SCRIVNER_WALKS.
only=()
for walk in ${SCRIVNER_WALKS:-}; do
  only+=("-only-testing:ScrivnerUITests/WalkthroughTests/$walk")
done

echo "== walkthrough on $DEVICE${SCRIVNER_WALKS:+ (only: $SCRIVNER_WALKS)}" | tee -a "$LOG"
rm -rf "$RESULT" build/screenshots build/screenshots-raw build/logs/hang-sample-*.txt
watch_for_a_hang &
watcher=$!
xcodebuild test \
  -project App/Scrivner.xcodeproj \
  -scheme Scrivner \
  -destination "platform=iOS Simulator,id=$SIMULATOR" \
  ${only[@]+"${only[@]}"} \
  -parallel-testing-enabled NO \
  -test-timeouts-enabled YES \
  -default-test-execution-time-allowance 900 \
  -maximum-test-execution-time-allowance 900 \
  -derivedDataPath build/DerivedData-walkthrough \
  -resultBundlePath "$RESULT" \
  2>&1 | scrub | tee -a "$LOG" | grep -E "^(Test Case|Test Suite|\*\*|.*error:|.*: error|Testing started|.*passed|.*failed)"
# The first command's own result: nothing may come between the pipeline and this line.
status="${PIPESTATUS[0]}"
walks_ran=1
kill "$watcher" 2>/dev/null
wait "$watcher" 2>/dev/null

# The pictures are kept whether or not every step passed: a failed step's picture says why.
echo "== screenshots" | tee -a "$LOG"
count=0
if [ -d "$RESULT" ]; then
  xcrun xcresulttool export attachments --path "$RESULT" --output-path build/screenshots-raw >>"$LOG" 2>&1 || true
  if [ -f build/screenshots-raw/manifest.json ]; then
    count="$(/usr/bin/python3 - build/screenshots-raw build/screenshots <<'PY'
import json, os, re, shutil, sys
raw, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
with open(os.path.join(raw, "manifest.json"), encoding="utf-8") as handle:
    manifest = json.load(handle)
count = 0
for test in manifest:
    for attachment in test.get("attachments", []):
        source = os.path.join(raw, attachment.get("exportedFileName", ""))
        if not os.path.isfile(source):
            continue
        name = attachment.get("suggestedHumanReadableName") or attachment.get("exportedFileName")
        # "margin-layout_0_ABCD-....png" -> "margin-layout.png"
        stem, extension = os.path.splitext(name)
        stem = re.sub(r"_\d+_[0-9A-Fa-f-]{36}$", "", stem)
        stem = re.sub(r"[^A-Za-z0-9._-]+", "-", stem) or "screenshot"
        target = os.path.join(out, stem + (extension or ".png"))
        number = 2
        while os.path.exists(target):
            target = os.path.join(out, f"{stem}-{number}{extension or '.png'}")
            number += 1
        shutil.copyfile(source, target)
        count += 1
print(count)
PY
)"
  fi
fi
ls build/screenshots 2>/dev/null | tee -a "$LOG"

# With SCRIVNER_PRINT_SCREENSHOTS=1, a small copy of each picture is also printed as text, so the
# pictures can be read back out of a log where the files themselves cannot be fetched.
if [ "${SCRIVNER_PRINT_SCREENSHOTS:-0}" = "1" ]; then
  mkdir -p build/screenshots-small
  for picture in build/screenshots/*.png; do
    [ -f "$picture" ] || continue
    small="build/screenshots-small/$(basename "${picture%.png}").jpg"
    sips -Z 900 -s format jpeg -s formatOptions 55 "$picture" --out "$small" >/dev/null 2>&1 || continue
    echo "-----BEGIN SCREENSHOT $(basename "$small")-----"
    base64 -i "$small" | fold -w 160
    echo "-----END SCREENSHOT-----"
  done
  for description in build/screenshots/*.txt; do
    [ -f "$description" ] || continue
    echo "-----BEGIN SCREEN DESCRIPTION $(basename "$description")-----"
    head -c 60000 "$description"
    echo
    echo "-----END SCREEN DESCRIPTION-----"
  done
fi

print_trace
if [ "$status" -ne 0 ]; then
  say_why
  fail "a step of the walkthrough did not pass (${count:-0} screenshots were still saved to build/screenshots)"
fi
# A walk that passed without leaving a single picture did not really run.
[ "${count:-0}" -gt 0 ] || fail "the walkthrough passed but saved no screenshots"

# What the app wrote. The last step of the walkthrough leaves one finished session behind for this.
echo "== the session folders the app wrote" | tee -a "$LOG"
xcrun simctl bootstatus "$SIMULATOR" -b >>"$LOG" 2>&1 || true
container="$(xcrun simctl get_app_container "$SIMULATOR" "$bundle" data 2>>"$LOG")" \
  || fail "the app's files could not be found in the simulator"
rm -rf build/walkthrough-sessions
mkdir -p build/walkthrough-sessions
if [ -n "${SCRIVNER_WALKS:-}" ] && [ -z "$(ls -A "$container/Documents/Sessions" 2>/dev/null)" ]; then
  echo "The walks that were run left no session folder behind; nothing for the checker to read." | tee -a "$LOG"
  let_the_log_catch_up
  echo "WALKTHROUGH OK (${count:-0} screenshots; only: $SCRIVNER_WALKS)"
  exit 0
fi
cp -R "$container/Documents/Sessions/." build/walkthrough-sessions/ 2>>"$LOG" \
  || fail "the app's Sessions folder could not be copied out of the simulator"

if ! build_output="$(swift build --package-path Core --product scrivner-check 2>&1)"; then
  echo "$build_output" | scrub | tee -a "$LOG"
  fail "the checker does not build"
fi
check="$(swift build --package-path Core --show-bin-path)/scrivner-check"
"$check" build/walkthrough-sessions 2>&1 | scrub | tee -a "$LOG"
[ "${PIPESTATUS[0]}" -eq 0 ] || fail "the checker does not accept a session folder the app wrote"

# What is inside the media files. The stand-in recorder does not write what a real recording will
# carry, so lines about audio/ are for information until stage 1c. Photos and clips are held to
# the full rule already: any problem or warning about one of them fails the run, and so does not
# being able to look.
echo "== what is inside the media files (audio: for information; photos and clips: must be clean)" | tee -a "$LOG"
exiftool="$(tools/get-exiftool.sh 2>>"$LOG" | tail -1)" || true
if [ -z "${exiftool:-}" ] || [ ! -x "$exiftool" ]; then
  fail "ExifTool could not be fetched, so the photos and clips the app wrote could not be looked inside"
fi
media_report="$("$check" --media --exiftool "$exiftool" build/walkthrough-sessions 2>&1 | scrub)"
echo "$media_report" | tee -a "$LOG"
if echo "$media_report" | grep -qE "PROBLEM +media tags|Media tags were not checked"; then
  fail "the media files the app wrote could not be looked inside"
fi
if echo "$media_report" | grep -qE "^ +(PROBLEM|warning) +(video|photos)/"; then
  fail "the checker found a fault inside a photo or clip the app wrote"
fi
photos_checked="$(find build/walkthrough-sessions -type f -path '*/photos/*' | wc -l | tr -d ' ')"
clips_checked="$(find build/walkthrough-sessions -type f -path '*/video/*.mov' | wc -l | tr -d ' ')"
# The clip walk must leave clips behind, or the check above looked at nothing.
case " ${SCRIVNER_WALKS:-test5AClip} " in
  *" test5AClip "*) [ "$clips_checked" -gt 0 ] || fail "the clip walk ran but left no clip for the checker" ;;
esac

# With SCRIVNER_PRINT_SCREENSHOTS=1, what the app wrote is printed too: the record of each session
# and its notes, as the workbench and a person would read them.
if [ "${SCRIVNER_PRINT_SCREENSHOTS:-0}" = "1" ]; then
  find build/walkthrough-sessions -type f | sort | sed 's/^/  /'
  for record in build/walkthrough-sessions/*/session.json build/walkthrough-sessions/*/notes.md; do
    [ -f "$record" ] || continue
    echo "-----BEGIN SCREEN DESCRIPTION $(basename "$(dirname "$record")" | tr ' /' '__')__$(basename "$record").txt-----"
    head -c 40000 "$record"
    echo
    echo "-----END SCREEN DESCRIPTION-----"
  done
fi

let_the_log_catch_up
echo "WALKTHROUGH OK (${count:-0} screenshots; $photos_checked photos and $clips_checked clips looked inside${SCRIVNER_WALKS:+; only: $SCRIVNER_WALKS})"
