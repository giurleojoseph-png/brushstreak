#!/bin/bash
# Builds and tests BrushStreak, then photographs every screen with sample data.
# Usage: ci.sh build, then ci.sh test
set -uo pipefail
APP_ID=com.example.brushstreak
mkdir -p out/shots out/ui
say() { echo "$*" | tee -a out/summary.txt; }
problems() { grep -E "(error|warning): " "$1" | grep -v "appintentsmetadataprocessor" | sed "s#$PWD/##" | sort -u | head -80; }
results() { grep -E "Test Case .*(failed|passed)|error: |\*\* TEST" "$1" | sed -E 's/^.*Test Case/Test Case/' | cut -c1-1500; }
keep_tail() { tail -c 150000 "out/$1.log" > "out/$1-tail.log"; rm -f "out/$1.log"; }
# The tests run on the optimized build, because that is the one installed on the phone.
OPTIMIZED="-configuration Release ONLY_ACTIVE_ARCH=YES ENABLE_TESTABILITY=YES SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG"

if [ "$1" = build ]; then
  say "commit $(git rev-parse HEAD)"
  ls -d /Applications/Xcode*.app > out/xcodes.txt
  xcrun simctl list runtimes >> out/xcodes.txt
  # macOS 15 uses the version of the real install. Newer Macs try the newest iOS.
  WANT="26.3 26.2 26.4.1 26.4 26.5 26.6"
  case "$(sw_vers -productVersion)" in 15.*) ;; *)
    WANT="$(ls -d /Applications/Xcode_27*.app 2>/dev/null | sed -E 's/.*Xcode_(.*)\.app/\1/' | sort -Vr | xargs) $WANT" ;; esac
  for v in $WANT; do
    X=/Applications/Xcode_$v.app
    [ -d "$X" ] || continue
    export DEVELOPER_DIR=$X/Contents/Developer
    xcodebuild -project BrushStreak.xcodeproj -scheme BrushStreak -showdestinations > out/destinations.txt 2>&1
    UDID=$(grep "platform:iOS Simulator" out/destinations.txt | grep -E "name:iPhone 1[678]( Pro)? }" | grep -v placeholder | tail -1 | sed -E 's/.*id:([0-9A-F-]+).*/\1/')
    [ -n "$UDID" ] && break
  done
  printf 'export DEVELOPER_DIR="%s"\nUDID="%s"\n' "$DEVELOPER_DIR" "$UDID" > /tmp/chosen.sh
  say "$(xcodebuild -version | tr '\n' ' ') on $(grep "$UDID" out/destinations.txt | head -1 | xargs)"

  xcodebuild -project BrushStreak.xcodeproj -scheme BrushStreak -configuration Release -destination 'generic/platform=iOS' \
    -derivedDataPath dd-device CODE_SIGNING_ALLOWED=NO build > out/device.log 2>&1
  say "device build exit $?"
  problems out/device.log > out/device-problems.txt

  # Only the automated tests write to the simulator's Health app, so the shipped app never asks to.
  /usr/libexec/PlistBuddy -c "Add :NSHealthUpdateUsageDescription string Automated tests add sample sleep." BrushStreak/Info.plist
  xcodebuild -project BrushStreak.xcodeproj -scheme BrushStreak -destination "id=$UDID" -derivedDataPath dd $OPTIMIZED build-for-testing > out/build.log 2>&1
  code=$?
  say "optimized simulator build exit $code"
  problems out/build.log > out/test-problems.txt
  keep_tail device; keep_tail build
  exit $code
fi

. /tmp/chosen.sh
xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b > /dev/null
T="xcodebuild -project BrushStreak.xcodeproj -scheme BrushStreak -destination id=$UDID -derivedDataPath dd $OPTIMIZED"
$T -only-testing:BrushStreakTests test-without-building > out/unit.log 2>&1
say "unit tests exit $?: $(grep -E "Executed" out/unit.log | tail -1 | xargs)"
results out/unit.log > out/unit.txt
rm -rf ui.xcresult
$T -only-testing:BrushStreakUITests -resultBundlePath ui.xcresult test-without-building > out/ui.log 2>&1
say "robot tests exit $?: $(grep -E "Executed" out/ui.log | tail -1 | xargs)"
results out/ui.log > out/ui.txt
xcrun xcresulttool export attachments --path ui.xcresult --output-path /tmp/att > /dev/null 2>&1
python3 - <<'P'
import json, os, re, subprocess
try: m = json.load(open('/tmp/att/manifest.json'))
except Exception as e: print('no attachments', e); m = []
for t in m:
    for a in t.get('attachments', []):
        n = re.sub(r'_\d+_[0-9A-F-]{30,}', '', a.get('suggestedHumanReadableName', a['exportedFileName']))
        f = '/tmp/att/' + a['exportedFileName']
        if f.endswith('.txt'): open('out/ui/'+n+('' if n.endswith('.txt') else '.txt'),'w').write(open(f, errors='replace').read())
        if f.endswith('.png'): subprocess.run(['sips','-s','format','jpeg','-s','formatOptions','85','-Z','1500',f,'--out','out/ui/'+os.path.splitext(n)[0]+'.jpg'], stdout=subprocess.DEVNULL)
P
cp "$(xcrun simctl get_app_container "$UDID" $APP_ID data)/Library/Caches/notes.txt" out/notes.txt 2>/dev/null
APP=$(ls -d dd/Build/Products/Release-iphonesimulator/BrushStreak.app 2>/dev/null)
if [ -n "$APP" ]; then
  xcrun simctl install "$UDID" "$APP"
  xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
  shot() { # name, appearance, demo scene
    xcrun simctl ui "$UDID" appearance "$2"
    xcrun simctl launch --terminate-running-process "$UDID" $APP_ID -demo "$3" >> out/launch.log 2>&1
    sleep "${4:-4}"
    xcrun simctl io "$UDID" screenshot /tmp/s.png > /dev/null 2>&1
    sips -s format jpeg -s formatOptions 85 -Z 1500 /tmp/s.png --out "out/shots/$1.jpg" > /dev/null
    grep -q $APP_ID <<< "$(xcrun simctl spawn "$UDID" launchctl list)" || say "NOT RUNNING after $1"
  }
  for s in morning asleep upcoming missed night perfect history settings widgets timer setup0 setup1 setup2 setup3; do shot "light-$s" light $s; done
  for s in morning night nightlate history settings widgets nighttimer setup0; do shot "dark-$s" dark $s; done
fi
ls -t ~/Library/Logs/DiagnosticReports/BrushStreak* 2>/dev/null | head -3 | while read -r f; do cp "$f" out/; done
keep_tail unit; keep_tail ui
say "finished"
