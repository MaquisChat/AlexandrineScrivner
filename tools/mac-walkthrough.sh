#!/bin/bash
# Builds the app for the simulator, walks through it the way a person would (the UI tests in
# App/UITests), and saves a picture of each screen to build/screenshots-<suite>/.
#
#   tools/mac-walkthrough.sh                       the walks on an iPhone
#   SCRIVNER_SUITE=pad tools/mac-walkthrough.sh    the walks on an iPad
#
# Runs on a Mac. There are two suites: "phone" (the default; the walks in WalkthroughTests, on a
# simulated "iPhone 17 Pro") and "pad" (the walks in PadWalkthroughTests, whose names begin
# "testPad", on a simulated iPad mini; one is made if the Mac has none). SCRIVNER_SIMULATOR names
# another simulator.
# SCRIVNER_WALKS="test3AWholeSession testPad0AStrokeDoesNotMoveThePage" runs only those walks, each
# in the suite it belongs to; a suite with none of them says so and ends at once. Without it every
# walk of the suite runs. With only some walks run, a session folder may not have been left
# behind, and that is then not counted as a failure, unless one of them is a walk that must leave
# handwriting behind: every walk on the iPad, and test7InkOnThePhone on the iPhone.
# The log is saved to build/logs/walkthrough-<suite>-<time>.log, scrubbed like the other logs.
# The session folders the app wrote in the simulator are copied to
# build/walkthrough-sessions-<suite>/ and checked with scrivner-check: what the app writes must be
# a session folder the checker accepts.
# In the simulator the app keeps a record of what it did (App/Sources/Trace.swift). With
# SCRIVNER_PRINT_SCREENSHOTS=1 that record is printed, and after a failure so is everything else
# that says why: each step the walk took with its time, the files the app wrote, where the app
# was stuck if it stopped answering, and any crash report.
# Last line: "WALKTHROUGH OK (<n> screenshots; <p> photos, <c> clips and <k> handwriting pictures
# looked inside)", "WALKTHROUGH OK (no walks for this suite)" or
# "WALKTHROUGH FAILED: <why>, log: <path>".
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
# shellcheck source=tools/mac-lib.sh
. tools/mac-lib.sh
use_installed_xcode

SUITE="${SCRIVNER_SUITE:-phone}"
case "$SUITE" in
  phone) CLASS="WalkthroughTests"; usual_device="iPhone 17 Pro" ;;
  pad) CLASS="PadWalkthroughTests"; usual_device="iPad mini (A17 Pro)" ;;
  *) echo "WALKTHROUGH FAILED: SCRIVNER_SUITE must be phone or pad, not $SUITE"; exit 1 ;;
esac

# Which walks: every walk of this suite, or those named in SCRIVNER_WALKS that belong to it.
only=()
WALKS=""
for walk in ${SCRIVNER_WALKS:-}; do
  case "$walk" in
    testPad*) [ "$SUITE" = "pad" ] || continue ;;
    *) [ "$SUITE" = "phone" ] || continue ;;
  esac
  only+=("-only-testing:ScrivnerUITests/$CLASS/$walk")
  WALKS="${WALKS:+$WALKS }$walk"
done
if [ -n "${SCRIVNER_WALKS:-}" ] && [ -z "$WALKS" ]; then
  echo "WALKTHROUGH OK (no walks for this suite)"
  exit 0
fi
[ -n "$WALKS" ] || only=("-only-testing:ScrivnerUITests/$CLASS")

mkdir -p build/logs
LOG="build/logs/walkthrough-$SUITE-$(date +%Y%m%d-%H%M%S).log"
DEVICE="${SCRIVNER_SIMULATOR:-$usual_device}"
RESULT="build/walkthrough-$SUITE.xcresult"
SHOTS="build/screenshots-$SUITE"
SESSIONS="build/walkthrough-sessions-$SUITE"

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
# afterwards for the files the app wrote. For the iPad suite, when there is none of that name:
# any iPad mini, then any iPad.
find_simulator() {
  xcrun simctl list devices available -j 2> >(scrub >>"$LOG") | /usr/bin/python3 -c '
import json, re, sys
want, suite = sys.argv[1], sys.argv[2]
found = []
for runtime, devices in json.load(sys.stdin).get("devices", {}).items():
    version = re.search(r"iOS-(\d+)-(\d+)", runtime)
    if not version:
        continue
    for device in devices:
        if not device.get("isAvailable", True):
            continue
        name = device.get("name", "")
        if name == want:
            rank = 3
        elif suite == "pad" and name.startswith("iPad mini"):
            rank = 2
        elif suite == "pad" and (name.startswith("iPad") or name == "Scrivner iPad"):
            rank = 1
        else:
            continue
        found.append((rank, (int(version.group(1)), int(version.group(2))), device["udid"], name))
best = sorted(found)[-1] if found else None
print(best[2] + " " + best[3] if best else "")
' "$1" "$SUITE"
}
found="$(find_simulator "$DEVICE")"
if [ -z "$found" ] && [ "$SUITE" = "pad" ]; then
  # This Mac has no simulated iPad: one is made, on the newest system it has, an iPad mini if it can be.
  echo "== making a simulated iPad" | tee -a "$LOG"
  wanted="$(xcrun simctl list -j runtimes 2> >(scrub >>"$LOG") | /usr/bin/python3 -c '
import json, sys
runtimes = [r for r in json.load(sys.stdin).get("runtimes", [])
            if r.get("isAvailable") and r.get("identifier", "").startswith("com.apple.CoreSimulator.SimRuntime.iOS-")]
runtimes.sort(key=lambda r: [int(part) for part in r.get("version", "0").split(".") if part.isdigit()])
if runtimes:
    newest = runtimes[-1]
    pads = [d for d in newest.get("supportedDeviceTypes", []) if d.get("productFamily") == "iPad"]
    minis = [d for d in pads if d.get("name", "").startswith("iPad mini")]
    chosen = (minis or pads)[-1] if (minis or pads) else None
    if chosen:
        print(chosen["identifier"], newest["identifier"])
')"
  if [ -n "$wanted" ]; then
    # shellcheck disable=SC2086
    xcrun simctl create "Scrivner iPad" $wanted >/dev/null 2> >(scrub >>"$LOG") || true
    found="$(find_simulator "Scrivner iPad")"
  fi
fi
[ -n "$found" ] || fail "the requested simulator was not found"
SIMULATOR="${found%% *}"
DEVICE="${found#* }"
xcrun simctl boot "$SIMULATOR" 2>&1 | scrub >>"$LOG" || true        # already booted is fine
xcrun simctl bootstatus "$SIMULATOR" -b 2>&1 | scrub >>"$LOG" || fail "the simulator did not start"

bundle="$(awk -F'= *' '/^BUNDLE_ID_PREFIX/ { print $2; exit }' App/Local.xcconfig).scrivner"

# Where the app keeps its files in the simulator, or nothing if it is not installed yet.
app_files() {
  xcrun simctl get_app_container "$SIMULATOR" "$bundle" data 2>/dev/null
}

# The simulator may still have the previous run's trace. Clear it before the watcher starts,
# keeping the trace through all app launches within this run.
files="$(app_files)" || files=""
if [ -n "$files" ]; then
  rm -f "$files/Library/Caches/walk-trace.txt" || fail "the old simulator trace could not be cleared"
fi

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

# What the app wrote, printed: the files, each handwriting picture with what is written inside it,
# and each session's record and notes, as the workbench and a person would read them.
print_what_was_written() {
  local picture name record tool
  find "$SESSIONS" -type f | sort | sed 's/^/  /'
  tool="${exiftool:-}"
  if [ -z "$tool" ]; then
    tool="$(tools/get-exiftool.sh 2>>"$LOG" | tail -1)" || tool=""
  fi
  # The handwriting pictures themselves, as they would be shared and imported.
  mkdir -p "$SHOTS-small"
  while IFS= read -r picture; do
    [ -n "$picture" ] || continue
    sips -g pixelWidth -g pixelHeight -g hasAlpha "$picture" 2>/dev/null | sed 's/^/  /' | scrub
    # Everything the workbench's reader finds inside it: whether the time and the device read back.
    if [ -n "$tool" ] && [ -x "$tool" ]; then
      "$tool" -a -G1 -s --System:all "$picture" 2>&1 | sed 's/^/  /' | scrub
    fi
    name="$(basename "$(dirname "$(dirname "$picture")")" | tr ' /' '__')__ink__$(basename "${picture%.png}").jpg"
    sips -Z 1600 -s format jpeg -s formatOptions 70 "$picture" --out "$SHOTS-small/$name" >/dev/null 2>&1 || continue
    echo "-----BEGIN SCREENSHOT $name-----"
    base64 -i "$SHOTS-small/$name" | fold -w 160
    echo "-----END SCREENSHOT-----"
  done <<< "$(find "$SESSIONS" -type f -path '*/ink/*.png' | sort)"
  for record in "$SESSIONS"/*/session.json "$SESSIONS"/*/notes.md; do
    [ -f "$record" ] || continue
    echo "-----BEGIN SCREEN DESCRIPTION $(basename "$(dirname "$record")" | tr ' /' '__')__$(basename "$record").txt-----"
    head -c 40000 "$record"
    echo
    echo "-----END SCREEN DESCRIPTION-----"
  done
}

# How long one walk may take before it is given up as hung. A walk on the iPad asks the screen
# several hundred questions (every stroke is measured first), and on the slower kind of hosted
# Mac one question was measured at five seconds: the longest walk then needs about an hour.
allowance=900
if [ "$SUITE" = "pad" ]; then
  allowance=5400
fi

# The walks, run once. `test` builds them first; `test-without-building` runs what is built.
# Keep our screenshots and trace even if Xcode's optional simulator diagnostics would stall.
run_walks() {
  xcodebuild "$1" \
    -project App/Scrivner.xcodeproj \
    -scheme Scrivner \
    -destination "platform=iOS Simulator,id=$SIMULATOR" \
    ${only[@]+"${only[@]}"} \
    -parallel-testing-enabled NO \
    -collect-test-diagnostics never \
    -test-timeouts-enabled YES \
    -default-test-execution-time-allowance "$allowance" \
    -maximum-test-execution-time-allowance "$allowance" \
    -derivedDataPath build/DerivedData-walkthrough \
    -resultBundlePath "$RESULT" \
    2>&1 | scrub | tee -a "$LOG" | grep -E "^(Test Case|Test Suite|\*\*|.*error:|.*: error|Testing started|.*passed|.*failed)"
  # The first command's own result: nothing may come between the pipeline and this line.
  return "${PIPESTATUS[0]}"
}

# True when the log, from the line after the one given, shows that no walk began and that the
# reason was the simulator or the test runner not being ready. That says nothing about the app.
simulator_was_not_ready() {
  local part
  part="$(tail -n "+$(( $1 + 1 ))" "$LOG")"
  if grep -qE "^Test Case '-\[" <<< "$part"; then
    return 1
  fi
  grep -qE "failed to initialize for UI testing|Timed out waiting for AX loaded|Failed to (install or )?launch the test runner|hung before establishing connection|Lost connection to the test runner|Unable to boot the Simulator|Early unexpected exit" <<< "$part"
}

# Pictures of the simulator's screen are taken by this Mac whenever a walk asks for one, which it
# does by leaving a request in this folder. Asking the test system for a picture instead can time
# out on a slow Mac, and that ends the walk on the spot. A walk that gets no answer here asks the
# test system as before.
SHOT_REQUESTS="$(mktemp -d /tmp/scrivner-shots.XXXXXX)" || SHOT_REQUESTS=""
export TEST_RUNNER_SCRIVNER_SHOT_REQUESTS="$SHOT_REQUESTS"
watcher=""
photographer=""

stop_walk_helpers() {
  local helper
  for helper in "$watcher" "$photographer"; do
    [ -n "$helper" ] || continue
    kill "$helper" 2>/dev/null || true
    wait "$helper" 2>/dev/null || true
  done
  watcher=""
  photographer=""
  if [ -n "$SHOT_REQUESTS" ] && [ "$(cat /tmp/scrivner-shots-current 2>/dev/null)" = "$SHOT_REQUESTS" ]; then
    rm -f /tmp/scrivner-shots-current
  fi
}

# Keep captured pictures until they have been collected, even after stopping the helpers.
clean_up_walk() {
  stop_walk_helpers
  [ -z "$SHOT_REQUESTS" ] || rm -rf "$SHOT_REQUESTS"
}
trap clean_up_walk EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# The same thing said a second way, for a test system that does not pass the first on. It is
# taken away again once the walks are over, so that no later walk waits for a Mac that is not
# listening.
[ -z "$SHOT_REQUESTS" ] || printf '%s\n' "$SHOT_REQUESTS" > /tmp/scrivner-shots-current
take_pictures_when_asked() {
  local request stem
  [ -n "$SHOT_REQUESTS" ] || return 0
  while sleep 0.3; do
    for request in "$SHOT_REQUESTS"/*.request; do
      [ -f "$request" ] || continue
      stem="${request%.request}"
      if xcrun simctl io "$SIMULATOR" screenshot --type=png "$stem.part" >/dev/null 2>&1 && [ -s "$stem.part" ]; then
        mv "$stem.part" "$stem.png"
      else
        : > "$stem.failed"
      fi
      rm -f "$request"
    done
  done
}

echo "== walkthrough on $DEVICE${WALKS:+ (only: $WALKS)}" | scrub | tee -a "$LOG"
rm -rf "$RESULT" "$SHOTS" "$SHOTS-raw" "$SHOTS-small" build/logs/hang-sample-*.txt
watch_for_a_hang &
watcher=$!
take_pictures_when_asked &
photographer=$!
attempt=1
seen="$(wc -l < "$LOG" | tr -d ' ')"
run_walks test
status=$?
# A slow Mac's simulator is sometimes not ready when the walks are due to begin. Then nothing was
# walked, so it is tried again, twice at most, without building again; the last time on a
# simulator that has been shut down and started afresh.
while [ "$status" -ne 0 ] && [ "$attempt" -lt 3 ] && simulator_was_not_ready "$seen"; do
  attempt=$((attempt + 1))
  echo "== the simulator was not ready and the walks never began; trying again ($attempt of 3)" | tee -a "$LOG"
  if [ "$attempt" -eq 3 ]; then
    xcrun simctl shutdown "$SIMULATOR" 2>&1 | scrub >>"$LOG" || true
    xcrun simctl boot "$SIMULATOR" 2>&1 | scrub >>"$LOG" || true
    xcrun simctl bootstatus "$SIMULATOR" -b 2>&1 | scrub >>"$LOG" || true
  fi
  sleep 30
  rm -rf "$RESULT"
  seen="$(wc -l < "$LOG" | tr -d ' ')"
  run_walks test-without-building
  status=$?
done
walks_ran=1
stop_walk_helpers

# The pictures are kept whether or not every step passed: a failed step's picture says why.
echo "== screenshots" | tee -a "$LOG"
count=0
if [ -d "$RESULT" ]; then
  xcrun xcresulttool export attachments --path "$RESULT" --output-path "$SHOTS-raw" 2>&1 | scrub >>"$LOG" || true
  if [ -f "$SHOTS-raw/manifest.json" ]; then
    count="$(/usr/bin/python3 - "$SHOTS-raw" "$SHOTS" <<'PY'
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
# The pictures this Mac took for the walks are kept with the rest, under the names the walks gave
# them ("007-pad-typed.png" is "pad-typed"). Those a walk asked for only to look at are left out.
# A simulated iPad on its side is pictured as the screen itself lies, not as it is held.
if [ -n "$SHOT_REQUESTS" ]; then
  for picture in "$SHOT_REQUESTS"/*.png; do
    [ -f "$picture" ] || continue
    name="$(basename "$picture" .png)"
    name="${name#*-}"
    case "$name" in check-*) continue ;; esac
    mkdir -p "$SHOTS"
    target="$SHOTS/$name.png"
    number=2
    while [ -e "$target" ]; do
      target="$SHOTS/$name-$number.png"
      number=$((number + 1))
    done
    cp "$picture" "$target" && count=$(( ${count:-0} + 1 ))
  done
fi
ls "$SHOTS" 2>/dev/null | tee -a "$LOG"

# With SCRIVNER_PRINT_SCREENSHOTS=1, a small copy of each picture is also printed as text, so the
# pictures can be read back out of a log where the files themselves cannot be fetched.
if [ "${SCRIVNER_PRINT_SCREENSHOTS:-0}" = "1" ]; then
  mkdir -p "$SHOTS-small"
  for picture in "$SHOTS"/*.png; do
    [ -f "$picture" ] || continue
    small="$SHOTS-small/$(basename "${picture%.png}").jpg"
    sips -Z 900 -s format jpeg -s formatOptions 55 "$picture" --out "$small" >/dev/null 2>&1 || continue
    echo "-----BEGIN SCREENSHOT $(basename "$small")-----"
    base64 -i "$small" | fold -w 160
    echo "-----END SCREENSHOT-----"
  done
  for description in "$SHOTS"/*.txt; do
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
  # What the app had written by then is kept and printed all the same.
  files="$(app_files)" || files=""
  if [ -n "$files" ] && [ -d "$files/Documents/Sessions" ]; then
    echo "== what the app had written when the walk failed" | tee -a "$LOG"
    rm -rf "$SESSIONS"
    mkdir -p "$SESSIONS"
    cp -R "$files/Documents/Sessions/." "$SESSIONS/" 2> >(scrub >>"$LOG") || true
    if [ "${SCRIVNER_PRINT_SCREENSHOTS:-0}" = "1" ]; then
      print_what_was_written
    fi
  fi
  fail "a step of the walkthrough did not pass (${count:-0} screenshots were still saved to $SHOTS)"
fi
# A walk that passed without leaving a single picture did not really run.
[ "${count:-0}" -gt 0 ] || fail "the walkthrough passed but saved no screenshots"

# What the app wrote. The last step of the walkthrough leaves one finished session behind for this.
echo "== the session folders the app wrote" | tee -a "$LOG"
xcrun simctl bootstatus "$SIMULATOR" -b 2>&1 | scrub >>"$LOG" || true
container="$(xcrun simctl get_app_container "$SIMULATOR" "$bundle" data 2> >(scrub >>"$LOG"))" \
  || fail "the app's files could not be found in the simulator"
rm -rf "$SESSIONS"
mkdir -p "$SESSIONS"
# Whether the walks that ran must leave handwriting behind for the checker: every walk on the
# iPad does, and on the iPhone the one that shows a session with handwriting in it (which ran if
# it was named, or if every walk ran).
leaves_ink=0
leaves_clips=0
if [ "$SUITE" = "pad" ]; then
  leaves_ink=1
else
  case " ${WALKS:-test7InkOnThePhone} " in
    *" test7InkOnThePhone "*) leaves_ink=1 ;;
  esac
  case " ${WALKS:-test5AClip} " in
    *" test3AWholeSession "*|*" test5AClip "*|*" test6ClosedDuringAClip "*) leaves_clips=1 ;;
  esac
fi
if [ -n "$WALKS" ] && [ -z "$(ls -A "$container/Documents/Sessions" 2>/dev/null)" ]; then
  [ "$leaves_ink" = "0" ] || fail "a walk that leaves handwriting behind ran, but the app left no session folder for the checker"
  [ "$leaves_clips" = "0" ] || fail "a walk that leaves clips behind ran, but the app left no session folder for the checker"
  echo "The walks that were run left no session folder behind; nothing for the checker to read." | tee -a "$LOG"
  let_the_log_catch_up
  echo "WALKTHROUGH OK (${count:-0} screenshots; only: $WALKS)"
  exit 0
fi
cp -R "$container/Documents/Sessions/." "$SESSIONS/" 2> >(scrub >>"$LOG") \
  || fail "the app's Sessions folder could not be copied out of the simulator"

if ! build_output="$(swift build --package-path Core --product scrivner-check 2>&1)"; then
  echo "$build_output" | scrub | tee -a "$LOG"
  fail "the checker does not build"
fi
check="$(swift build --package-path Core --show-bin-path)/scrivner-check"
"$check" "$SESSIONS" 2>&1 | scrub | tee -a "$LOG"
[ "${PIPESTATUS[0]}" -eq 0 ] || fail "the checker does not accept a session folder the app wrote"

# What is inside the media files. The stand-in recorder does not write what a real recording will
# carry, so lines about audio/ are for information until stage 1c. Photos, clips and handwriting
# pictures are held to the full rule already: any problem or warning about one of them fails the
# run, and so does not being able to look.
echo "== what is inside the media files (audio: for information; photos, clips and handwriting: must be clean)" | tee -a "$LOG"
exiftool="$(tools/get-exiftool.sh 2>>"$LOG" | tail -1)" || true
if [ -z "${exiftool:-}" ] || [ ! -x "$exiftool" ]; then
  fail "ExifTool could not be fetched, so the photos and clips the app wrote could not be looked inside"
fi
media_report="$("$check" --media --exiftool "$exiftool" "$SESSIONS" 2>&1 | scrub)"
echo "$media_report" | tee -a "$LOG"
if echo "$media_report" | grep -qE "PROBLEM +media tags|Media tags were not checked"; then
  fail "the media files the app wrote could not be looked inside"
fi
if echo "$media_report" | grep -qE "^ +(PROBLEM|warning) +(video|photos|ink)/"; then
  fail "the checker found a fault inside a photo, clip or handwriting picture the app wrote"
fi
photos_checked="$(find "$SESSIONS" -type f -path '*/photos/*' | wc -l | tr -d ' ')"
clips_checked="$(find "$SESSIONS" -type f -path '*/video/*.mov' | wc -l | tr -d ' ')"
ink_checked="$(find "$SESSIONS" -type f -path '*/ink/*.png' | wc -l | tr -d ' ')"
# A walk that makes clips, or handwriting, must leave some behind, or the check above looked at nothing.
if [ "$leaves_clips" = "1" ]; then
  [ "$clips_checked" -gt 0 ] || fail "a walk that leaves clips behind ran, but no clip was left for the checker"
fi
if [ "$leaves_ink" = "1" ]; then
  [ "$ink_checked" -gt 0 ] || fail "a walk that leaves handwriting behind ran, but left no handwriting picture for the checker"
fi
# A handwriting picture is dark ink on solid white: one that can be seen through would show as
# black on black in some viewers.
while IFS= read -r picture; do
  [ -n "$picture" ] || continue
  if sips -g hasAlpha "$picture" 2>/dev/null | grep -q "hasAlpha: yes"; then
    fail "a handwriting picture the app wrote can be seen through (${picture#"$SESSIONS"/})"
  fi
done <<< "$(find "$SESSIONS" -type f -path '*/ink/*.png' | sort)"

# With SCRIVNER_PRINT_SCREENSHOTS=1, what the app wrote is printed too.
if [ "${SCRIVNER_PRINT_SCREENSHOTS:-0}" = "1" ]; then
  print_what_was_written
fi

let_the_log_catch_up
echo "WALKTHROUGH OK (${count:-0} screenshots; $photos_checked photos, $clips_checked clips and $ink_checked handwriting pictures looked inside${WALKS:+; only: $WALKS})"
