# BrushStreak

A private iPhone app that keeps you brushing and flossing. Your sleep sets the clock: you get 5 hours after waking up for the morning, and the 5 hours before you're usually asleep for the night. Do both, and the day counts toward your streak.

SwiftUI, SwiftData, HealthKit (read only), UserNotifications, WidgetKit and ActivityKit. No accounts, no network calls, no third-party code. Needs iOS 17 or later.

## Install on your iPhone

1. Install Xcode from the Mac App Store (free, large download). Open it once and add the **iOS** platform when asked. If the store says your macOS is too old, you do not have to upgrade: sign in with your Apple Account at https://developer.apple.com/download/all/ and get an older Xcode instead. On macOS Sequoia 15.6 or later, that is Xcode 26.3.
2. Unzip this folder somewhere that iCloud does not sync, such as Downloads. Synced Desktop or Documents folders can break code signing.
3. Double-click `BrushStreak.xcodeproj`.
4. In Xcode > Settings > Accounts (it may be called Apple Accounts), add your normal Apple Account. This is free. Do not join the paid program.
5. Click the blue BrushStreak project at the top of the left sidebar, then **Signing & Capabilities**. For both `BrushStreak` and `BrushStreakWidgets`, set **Team** to your name (Personal Team).
6. Optional: choose an iPhone simulator at the top of the window and press Command-U to run the tests. They take about a minute.
7. Connect the iPhone by cable, unlock it, and tap Trust. Choose it at the top of the window.
8. On the iPhone, turn on Settings > Privacy & Security > Developer Mode, then restart. The switch appears after the phone has been connected to Xcode.
9. Press Command-R. If the phone says "Untrusted Developer", go to Settings > General > VPN & Device Management, tap your Apple Account, tap Trust, then press Command-R again.

If Xcode says the bundle identifier or App Group is unavailable, click the project (not a target) > Build Settings, search for `BRUSH_BUNDLE_ID`, and add something unique to the end. The app, widget and App Group all follow that one value.

If Xcode says the profile doesn't include the `healthkit.background-delivery` entitlement, delete that one line from `BrushStreak/BrushStreak.entitlements`. Sleep is then read whenever the app opens, instead of also in the background.

The Run button installs the optimized build and does not attach Xcode's debugger, because Xcode 26's debugger has crashed apps at launch on some versions of iOS 27. To debug, change this in Product > Scheme > Edit Scheme > Run.

## Weekly renewal

With a free Apple Account, Apple's signing profile lasts 7 days, and then the app stops opening. Settings > This copy shows the exact time, and BrushStreak sends a notification the day before and again at the end. Once it has run out, connect the phone and press Command-R. Xcode then gets a new profile for another 7 days. Pressing it earlier usually changes nothing, because Xcode keeps using the old profile until it runs out.

Installing over the old copy keeps your history. **Deleting the app erases it.**

## Connect Fitbit sleep

1. Update Google Health to version 5.05 or later.
2. In Google Health, open Connections > Apps and services > Apple Health, tap Get started, agree, and turn on Sleep.
3. In BrushStreak, tap **Connect Apple Health** during setup or in Settings, and allow Sleep.

Your wake-up time can only arrive after Google Health has synced the tracker. Until then BrushStreak uses your usual hours. Tap **I'm up** to start the 5 hours yourself.

## First run

1. Go through setup: your usual hours, sleep data and reminders.
2. In Settings, tap **Send a test in 10 seconds**, lock the phone, then touch and hold the notification to see its buttons.
3. Swipe the app closed and wait for a real reminder.
4. To add the widget, touch and hold the Home Screen, tap Edit > Add Widget, and choose BrushStreak.
5. If you use a Sleep or other Focus, allow BrushStreak in it.

## How it behaves

- **Perfect day:** all four tasks, each inside its window. Missing a window ends the streak right away.
- **Forgot to log?** Tapping a task after its window closed asks whether you did it in time. Any past day can be corrected in History.
- **Late sleep data:** if it shows you woke up later than assumed, the window moves, a streak that looked lost comes back, and tasks marked late are corrected. Something counted as in time never turns late.
- **Days** turn over in the middle of your usual sleep, not at midnight, so brushing at 2 AM belongs to the evening before.
- **Going to bed early:** one tap opens the night window right away.
- **Lock Screen countdown:** while a window is open, the time left shows on the Lock Screen and in the Dynamic Island, with Brush and Floss buttons. iOS only lets an app start this while the app is open, so it appears once you open BrushStreak during a window. Turn it off in Settings.
- **Time zones:** a task is filed under the local date when you did it. Travel never moves old records.
- **First reminders** repeat weekly inside iOS and do not need the app to run.
- **Follow-ups and last calls** are one-time notifications, because they must be cancellable. iOS allows 64 pending notifications per app, so they are set about a week ahead. They refresh when you open the app, use a notification button, or new sleep data arrives.
- **Learning:** after five nights, your usual hours follow your real sleep. Turn this off in Settings, or change an hour by hand.

## Layout

- `Core/`: days, windows, streaks, sleep analysis, reminder planning, timer. No Apple UI frameworks.
- `Shared/`: colours, artwork, widget faces and the Lock Screen countdown.
- `BrushStreak/`: the app. `Demo.swift` holds sample data for screenshots, in debug builds only.
- `BrushStreakWidgets/`: Home Screen and Lock Screen widgets.
- `BrushStreakTests/`: tests. `swift test` runs all except the SwiftData ones, without Xcode's simulator.
