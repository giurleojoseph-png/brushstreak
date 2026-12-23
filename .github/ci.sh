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
# Only the automated tests write to the simulator's Health app, so the shipped app never asks to.
/usr/libexec/PlistBuddy -c "Add :NSHealthUpdateUsageDescription string Automated tests add sample sleep." BrushStreak/Info.plist
T="xcodebuild -project BrushStreak.xcodeproj -scheme BrushStreak -destination id=$UDID -derivedDataPath dd"
$T build-for-testing > out/build.log 2>&1
say "simulator build exit $?"
problems out/build.log > out/test-problems.txt
results() { grep -E "Test Case .*(failed|passed)|error: |\*\* TEST" "$1" | sed -E 's/^.*Test Case/Test Case/' | cut -c1-1500; }
$T -only-testing:BrushStreakTests test-without-building > out/unit.log 2>&1
say "unit tests exit $?: $(grep -E "Executed" out/unit.log | tail -1 | xargs)"
results out/unit.log > out/unit.txt
rm -rf ui.xcresult
$T -only-testing:BrushStreakUITests -resultBundlePath ui.xcresult test-without-building > out/ui.log 2>&1
say "robot tests exit $?: $(grep -E "Executed" out/ui.log | tail -1 | xargs)"
results out/ui.log > out/ui.txt
mkdir -p out/ui && xcrun xcresulttool export attachments --path ui.xcresult --output-path /tmp/att > /dev/null 2>&1
python3 - <<'P'
import json, os, re, subprocess
try: m = json.load(open('/tmp/att/manifest.json'))
except Exception as e: print('no attachments', e); m = []
for t in m:
    for a in t.get('attachments', []):
        n = re.sub(r'_\d+_[0-9A-F-]{30,}', '', a.get('suggestedHumanReadableName', a['exportedFileName']))
        f = '/tmp/att/' + a['exportedFileName']
        if f.endswith('.png'): subprocess.run(['sips','-s','format','jpeg','-s','formatOptions','85','-Z','1500',f,'--out','out/ui/'+os.path.splitext(n)[0]+'.jpg'], stdout=subprocess.DEVNULL)
P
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
for f in device build unit ui; do tail -c 150000 out/$f.log > out/$f-tail.log; rm -f out/$f.log; done
cat out/summary.txt
