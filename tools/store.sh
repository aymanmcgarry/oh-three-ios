#!/bin/bash
# The customers' version for real iPhones, without any key. It isn't signed, so it can't be installed or sent from here.
set -euo pipefail
ARCHIVE="$PWD/build-store/OhThree.xcarchive"; APP="$ARCHIVE/Products/Applications/OhThree.app"
xcodebuild archive -project OhThree.xcodeproj -scheme OhThree -configuration Release -derivedDataPath build-store/data \
  -destination "generic/platform=iOS" -archivePath "$ARCHIVE" CURRENT_PROJECT_VERSION="$BUILD" CODE_SIGNING_ALLOWED=NO \
  > store.log 2>&1 || { grep error: store.log; exit 1; }
/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" -c "Print CFBundleShortVersionString" -c "Print CFBundleVersion" -c "Print DTPlatformVersion" "$APP/Info.plist"
ls "$APP"
if strings -a "$APP/OhThree" | grep -nE "freshStart|sameAsBefore|photoFails|cameraRefused|DEMO_PHOTO|summerIsUsedUp|quickClock|movingPicture|planPageStays|planPageFails"; then echo "Left in the customers' version"; exit 1; fi
echo "No test shortcuts inside"
