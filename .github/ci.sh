#!/bin/bash
# Builds and tests BrushStreak, then photographs every screen with sample data.
set -uo pipefail
APP_ID=com.example.brushstreak
mkdir -p out/shots
say() { echo "$*" | tee -a out/summary.txt; }
say "commit $GITHUB_SHA"
ls -d /Applications/Xcode*.app > out/xcodes.txt
xcrun simctl list runtimes >> out/xcodes.txt

# Prefer the version used for the real install. Skip any without a matching simulator.
for v in 26.3 26.2 26.4.1 26.4 26.5 26.6; do
  X=/Applications/Xcode_$v.app
  [ -d "$X" ] || continue
  export DEVELOPER_DIR=$X/Contents/Developer
  xcodebuild -project BrushStreak.xcodeproj -scheme BrushStreak -showdestinations > out/destinations.txt 2>&1
  UDID=$(grep "platform:iOS Simulator" out/destinations.txt | grep -E "name:iPhone 1[67]( Pro)? }" | grep -v placeholder | tail -1 | sed -E 's/.*id:([0-9A-F-]+).*/\1/')
  [ -n "$UDID" ] && break
done
say "$(xcodebuild -version | tr '\n' ' ') on $(grep "$UDID" out/destinations.txt | head -1 | xargs)"

problems() { grep -E "(error|warning): " "$1" | grep -v "appintentsmetadataprocessor" | sed "s#$PWD/##" | sort -u | head -80; }

xcodebuild -project BrushStreak.xcodeproj -scheme BrushStreak -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath dd-device CODE_SIGNING_ALLOWED=NO build > out/device.log 2>&1
say "device build exit $?"
problems out/device.log > out/device-problems.txt

xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b > /dev/null
xcodebuild -project BrushStreak.xcodeproj -scheme BrushStreak -destination "id=$UDID" -derivedDataPath dd test > out/test.log 2>&1
say "tests exit $?"
problems out/test.log > out/test-problems.txt
grep -E "Test Case .*(failed|passed)|Executed|Testing failed|\*\* TEST" out/test.log | sed -E 's/^.*Test Case/Test Case/' > out/tests.txt
say "$(grep -E "Executed" out/tests.txt | tail -1 | xargs)"

APP=$(ls -d dd/Build/Products/Debug-iphonesimulator/BrushStreak.app 2>/dev/null)
if [ -n "$APP" ]; then
  xcrun simctl install "$UDID" "$APP"
  xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
  shot() { # name, appearance, demo scene
    xcrun simctl ui "$UDID" appearance "$2"
    xcrun simctl launch --terminate-running-process "$UDID" $APP_ID -demo "$3" >> out/launch.log 2>&1
    sleep "${4:-4}"
    xcrun simctl io "$UDID" screenshot /tmp/s.png > /dev/null 2>&1
    sips -s format jpeg -s formatOptions 85 -Z 1500 /tmp/s.png --out "out/shots/$1.jpg" > /dev/null
    xcrun simctl spawn "$UDID" launchctl list | grep -q $APP_ID || say "NOT RUNNING after $1"
  }
  for s in morning asleep upcoming missed night perfect history settings widgets timer setup0 setup1 setup2 setup3; do shot "light-$s" light $s; done
  for s in morning night nightlate history settings widgets nighttimer setup0; do shot "dark-$s" dark $s; done
fi
ls -t ~/Library/Logs/DiagnosticReports/BrushStreak* 2>/dev/null | head -3 | while read -r f; do cp "$f" out/; done
tail -c 200000 out/device.log > out/device-tail.log; tail -c 300000 out/test.log > out/test-tail.log; rm -f out/device.log out/test.log
cat out/summary.txt
