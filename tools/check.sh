#!/bin/bash
# Builds once, then runs tests on several pretend devices. Used by .github/workflows/check.yml.
# Each line in $RUNS is: name | device | iOS version start | tests to run (empty = all but the random tapping and the store pictures)
set -uo pipefail
RESULTS="${RESULTS:-results}"; mkdir -p "$RESULTS"; FAILED=0
xcodebuild -version
# A switch can't stand everywhere. Take out the ones that do not build, and try again.
if [[ "$RUNS" == *"|screens"* ]]; then
  for _ in 1 2 3 4 5 6; do
    xcodebuild build -project OhThree.xcodeproj -scheme OhThree -destination "generic/platform=iOS Simulator" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > "$RESULTS/switches.log" 2>&1 && break
    grep -E "error:" "$RESULTS/switches.log" | sort -u | cut -c1-300 | head -20
    out=$(python3 tools/every_switch.py drop "$RESULTS/switches.log"); echo "$out switches taken out"; [ "$out" = 0 ] && break
  done
fi
xcodebuild build-for-testing -project OhThree.xcodeproj -scheme OhThree -destination "generic/platform=iOS Simulator" \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO > "$RESULTS/build.log" 2>&1 || { grep -E "error:" "$RESULTS/build.log" | sort -u | head -40; exit 1; }
grep -E "warning: " "$RESULTS/build.log" | grep "/OhThree/OhThree" | sort -u || true

# "breaks" as the tests to run means: hide one fault at a time, and every time a test has to fail. See tools/breaks.py. Names after it pick only those faults.
# "screens 1/3" does the same with the first third of the switches from tools/every_switch.py.
hide_and_seek() {
  local list="python3 tools/breaks.py list"; [ -n "${3:-}" ] && list="python3 tools/every_switch.py list $3"
  while IFS='|' read -r fault test; do
    [ -n "${2// /}" ] && [[ " $2 " != *" $fault "* ]] && continue
    # The Mac is taken away after 200 minutes, so stop before that and say what is left.
    [ "$SECONDS" -gt 10800 ] && { echo "NOT RUN $fault"; FAILED=1; continue; }
    # A fault can make a test wait forever. Then the test is stopped, which counts as noticed, and if even that fails the whole run is.
    TEST_RUNNER_BREAK="$fault" perl -e 'alarm 1200; exec @ARGV' xcodebuild test-without-building -project OhThree.xcodeproj -scheme OhThree -destination "id=$1" -derivedDataPath build \
      -parallel-testing-enabled NO -test-timeouts-enabled YES -default-test-execution-time-allowance 420 -maximum-test-execution-time-allowance 420 "-only-testing:$test" > "$RESULTS/fault-${fault//\//_}.log" 2>&1 < /dev/null && { echo "NOT NOTICED $fault ($test)"; FAILED=1; continue; }
    why=$(grep -m1 -E "^[^ ]+: error: -\[" "$RESULTS/fault-${fault//\//_}.log" | sed 's/.*error: //' | cut -c1-300)
    [ -n "$why" ] && echo "noticed $fault: $why" || { echo "UNCLEAR $fault: the test did not run properly"; FAILED=1; }
  done < <($list)
}

while IFS='|' read -r name device ios tests; do
  [ -z "$name" ] && continue
  runtime=$(xcrun simctl list runtimes -j | python3 -c "
import json, sys
want, device = sys.argv[1:]
found = [r for r in json.load(sys.stdin)['runtimes'] if r['isAvailable'] and r['platform'] == 'iOS' and r['version'].startswith(want)]
# Some versions of iOS are made for one phone only, so take one that knows this device.
fits = [r for r in found if any(d['name'] == device for d in r.get('supportedDeviceTypes', []))]
print((fits or found)[-1]['identifier'] if found else '')" "$ios" "$device")
  id=$(xcrun simctl create "check-$name" "$device" "$runtime") || { echo "NO DEVICE: $name ($device, iOS $ios)"; FAILED=1; continue; }
  echo "=== $name: $device, $runtime"
  # The very first start on a new device can take minutes on a slow Mac, so that happens here and not inside a test.
  xcrun simctl boot "$id"; xcrun simctl bootstatus "$id" -b > /dev/null
  xcrun simctl install "$id" build/Build/Products/Debug-iphonesimulator/OhThree.app
  for _ in 1 2 3; do xcrun simctl launch "$id" app.ohthree.camera > /dev/null && break; sleep 20; done
  sleep 15; xcrun simctl terminate "$id" app.ohthree.camera; xcrun simctl uninstall "$id" app.ohthree.camera
  [[ "$tests" == screens* ]] && { read -r _ part only <<< "$tests"; hide_and_seek "$id" "$only" "$part"; xcrun simctl shutdown "$id"; xcrun simctl delete "$id"; continue; }
  [[ "$tests" == breaks* ]] && { hide_and_seek "$id" "${tests#breaks}"; xcrun simctl shutdown "$id"; xcrun simctl delete "$id"; continue; }
  pick=(); for t in $tests; do pick+=("-only-testing:$t"); done
  [ -z "$tests" ] && pick=("-skip-testing:OhThreeUITests/RandomTappingTests" "-skip-testing:OhThreeUITests/StoreTests" "-skip-testing:OhThreeUITests/ArabicTests")
  # From iOS 27 on, the pretend App Store doesn't answer tests that run inside the app. Those run on iOS 26.
  [ -z "$tests" ] && [[ "$ios" == 27* ]] && pick+=("-skip-testing:OhThreeTests/PurchaseTests")
  # A name like "repeat10" runs its tests ten times, to catch what only goes wrong now and then.
  [[ "$name" == repeat* ]] && { times=${name//[^0-9]/}; [ "${times:-1}" -gt 1 ] && pick+=(-test-iterations "$times"); export TEST_RUNNER_MANY_ROUNDS=yes; } || unset TEST_RUNNER_MANY_ROUNDS
  # A name that starts with "hang" notes every few seconds what the app is busy with, and keeps the recordings.
  [[ "$name" == hang* ]] && { mkdir -p "$RESULTS/$name-busy"; while sleep 6; do app=$(pgrep -nx OhThree) && sample "$app" 1 -file "$RESULTS/$name-busy/$(date +%H%M%S).txt" > /dev/null 2>&1; done & watch=$!; }
  # What the app and iOS wrote down meanwhile.
  log=; [[ "$name" == repeat* ]] && { xcrun simctl boot "$id" 2> /dev/null; xcrun simctl bootstatus "$id" -b > /dev/null
    xcrun simctl spawn "$id" log stream --style compact --predicate 'process == "OhThree" AND (category == "trace" OR category == "EventDispatch" OR category == "Gesture" OR messageType == error OR messageType == fault OR eventMessage CONTAINS "present")' > "$RESULTS/$name-app.txt" 2>&1 & log=$!; }
  # On iOS 27 the pretend App Store often gives no prices the first time, so one throwaway purchase wakes it up.
  [[ "$ios" == 27* ]] && xcodebuild test-without-building -project OhThree.xcodeproj -scheme OhThree -destination "id=$id" -derivedDataPath build \
    -only-testing:OhThreeUITests/WalkthroughTests/testPaying > "$RESULTS/$name-warmup.log" 2>&1
  xcodebuild test-without-building -project OhThree.xcodeproj -scheme OhThree -destination "id=$id" -derivedDataPath build \
    -parallel-testing-enabled NO -test-timeouts-enabled YES -default-test-execution-time-allowance 600 -maximum-test-execution-time-allowance 1200 -resultBundlePath "out-$name.xcresult" > "$RESULTS/$name.log" 2>&1 "${pick[@]}" || FAILED=1
  grep -E "Test Case.*(passed|failed)|error:|^AUDIT|^memory|^random|\*\* " "$RESULTS/$name.log" | cut -c1-400
  xcrun xcresulttool export attachments --path "out-$name.xcresult" --output-path "$RESULTS/$name" > /dev/null || true
  [ -n "${watch:-}" ] && kill "$watch"; watch=
  [ -n "$log" ] && { kill "$log"; tail -c 60000000 "$RESULTS/$name-app.txt" > "$RESULTS/x" && mv "$RESULTS/x" "$RESULTS/$name-app.txt"; }
  [[ "$name" == hang* ]] || find "$RESULTS/$name" -name '*.mp4' -delete # screen recordings are too big to keep
  # What the Mac wrote down about crashes. It can take a moment to finish writing.
  sleep 10; mkdir -p "$RESULTS/$name-crashes"
  find ~/Library/Logs/DiagnosticReports \( -name 'OhThree*' -o -name 'SimMetal*' -o -name 'SimRender*' \) -newer "$RESULTS/build.log" -exec cp {} "$RESULTS/$name-crashes/" \; 2> /dev/null
  ls "$RESULTS/$name-crashes" | sed "s/^/CRASH $name: /"
  xcrun simctl shutdown "$id" || true; xcrun simctl delete "$id" || true
done <<< "$RUNS"

if [ "${RELEASE:-}" = yes ]; then
  echo "=== The app as customers get it"
  xcodebuild build -project OhThree.xcodeproj -scheme OhThree -configuration Release -destination "generic/platform=iOS" \
    -derivedDataPath release CODE_SIGNING_ALLOWED=NO > "$RESULTS/release.log" 2>&1 || { grep "error:" "$RESULTS/release.log" | sort -u; exit 1; }
  APP=release/Build/Products/Release-iphoneos/OhThree.app
  find "$APP" -type f | sort > "$RESULTS/release-files.txt"; du -sh "$APP"
  if strings -a "$APP/OhThree" | grep -nE "freshStart|sameAsBefore|photoFails|cameraRefused|cameraStops|longPause|DEMO_PHOTO|phoneFills|callComesIn|secondFails|secondNeverComes|summerIsUsedUp|pricesWereSeen|quickClock|movingPicture|planPageStays|planPageFails"; then echo "LEFTOVER test shortcut"; FAILED=1; else echo "No test shortcuts inside"; fi
  if grep -iE "storekit$|lifeguard|neon\.jpg|xctest" "$RESULTS/release-files.txt"; then echo "LEFTOVER test file"; FAILED=1; else echo "No test files inside"; fi
  LANGUAGES=$(cd "$APP" && ls -d *.lproj 2>/dev/null | tr '\n' ' '); echo "Languages inside: $LANGUAGES"
  EXPECTED=$(for code in en $(sed -n 's/^ *RELEASED_LANGUAGES: "\(.*\)"$/\1/p' project.yml); do echo "$code.lproj"; done | sort | tr '\n' ' ')
  FOUND=$(echo "$LANGUAGES" | tr ' ' '\n' | grep -vE '^(Base\.lproj)?$' | sort | tr '\n' ' ')
  if ! echo "$EXPECTED" | grep -q "ar.lproj" && grep "Alexandria" "$RESULTS/release-files.txt"; then echo "LEFTOVER Arabic letters"; FAILED=1; fi
  if [ "$FOUND" != "$EXPECTED" ]; then echo "WRONG languages: should be $EXPECTED"; FAILED=1; fi
fi
exit $FAILED
