import XCTest

/// Uses the real app like a person would: real database, real notifications, real Health data.
final class FlowTests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    private var shortName: String { name.replacingOccurrences(of: "[^A-Za-z]", with: "", options: .regularExpression).replacingOccurrences(of: "BrushStreakUITestsFlowTests", with: "") }

    override func setUp() {
        continueAfterFailure = false
    }

    private func photo(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func text(_ name: String, _ content: String) {
        let note = XCTAttachment(string: content)
        note.name = name
        note.lifetime = .keepAlways
        add(note)
    }

    /// iOS starts the closed app by itself to handle a button. A slow test Mac needs a while for
    /// that, and launching the app from here before it is finished would kill it halfway.
    private func waitUntilHandled(_ name: String) {
        let tapped = Date()
        while app.state == .notRunning, Date().timeIntervalSince(tapped) < 60 { usleep(200_000) }
        let started = Date().timeIntervalSince(tapped)
        while app.state == .runningBackground, Date().timeIntervalSince(tapped) < 90 { usleep(200_000) }
        text(name, String(format: "started after %.1f s, finished after %.1f s, state %d", started,
                          Date().timeIntervalSince(tapped), app.state.rawValue))
    }

    @discardableResult
    private func wait(_ element: XCUIElement, _ seconds: TimeInterval = 15, _ note: String = "", line: UInt = #line) -> XCUIElement {
        if !element.waitForExistence(timeout: seconds) {
            photo("missing-\(shortName)")
            text("missing-\(shortName)-app", app.debugDescription)
            text("missing-\(shortName)-springboard", springboard.debugDescription)
            XCTFail("not found: \(element) \(note)", line: line)
        }
        return element
    }

    /// The set-up hours. "Now" is 40 minutes after waking up, whatever time the test runs.
    private var hours: [String] {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let wake = (parts.hour! * 60 + parts.minute! - 40 + 1440) % 1440
        let json = "{\"wakeWeekday\":\(wake),\"wakeWeekend\":\(wake),\"bedtime\":\((wake + 1020) % 1440)}"
        return ["-schedule.v1", "<" + json.utf8.map { String(format: "%02x", $0) }.joined() + ">"]
    }

    func testWholeDay() throws {
        app.launchArguments = hours + ["-seedSleep", "40", "-resetData", "1"]
        app.launch()

        // Set-up.
        wait(app.buttons["Get started"]).tap()
        wait(app.buttons["Continue"]).tap()
        photo("1-sleep-step")
        wait(app.buttons["Connect Apple Health"]).tap()
        allowHealth()
        let remind = app.buttons["Turn on reminders"]
        wait(remind, 40, "after Apple Health")
        photo("2-reminder-step")
        remind.tap()
        wait(springboard.buttons["Allow"], 15, "notification permission").tap()

        // Today, with the wake-up time read from Apple Health.
        wait(app.buttons["Morning brush"], 20)
        let woke = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Woke up at'")).firstMatch
        wait(woke, 15, "wake-up time")
        XCTAssertFalse(app.buttons["I just woke up"].exists, "sleep data should have set the wake-up time")
        photo("3-today")

        // Settings: iOS holds the reminders and Apple Health gave us the nights.
        app.tabBars.buttons["Settings"].tap()
        photo("4-settings")
        wait(app.staticTexts["Nights found"], 10)
        XCTAssertTrue(app.staticTexts["8"].exists || app.staticTexts["Nights found, 8"].exists, "eight nights from Apple Health")
        let test = app.buttons["Send a test in 10 seconds"]
        for _ in 0..<6 where !test.isHittable { app.swipeUp() }
        photo("5-settings-bottom")
        wait(test).tap()

        // Close the app completely. The notification and its button must still work.
        XCUIDevice.shared.press(.home)
        app.terminate()
        let banner = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'Test: morning reminder'")).firstMatch
        wait(banner, 25, "test notification")
        photo("6-notification")
        banner.press(forDuration: 1.5)
        photo("7-notification-open")
        wait(springboard.buttons["Both done"], 10, "notification button").tap()
        waitUntilHandled("notification-button")
        XCTAssertNotEqual(app.state, .runningForeground, "the button must not open the app")

        // Logged without opening the app.
        app.launchArguments = []
        app.launch()
        let morning = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Morning. Done in time'")).firstMatch
        wait(morning, 15, "morning logged from the notification")
        photo("8-after-notification")

        // The night is locked. Going to bed early opens it, and all four make a perfect day.
        app.buttons["Night brush"].tap()
        let early = app.buttons["I'm going to bed now"]
        wait(early, 5, "question for a locked window")
        photo("9-too-early")
        early.tap()
        let done = NSPredicate(format: "value BEGINSWITH 'Done'")
        expectation(for: done, evaluatedWith: app.buttons["Night brush"])
        waitForExpectations(timeout: 8)
        app.buttons["Night floss"].tap()
        wait(app.staticTexts["Perfect day, All four, all in time."].exists ? app.staticTexts["Perfect day, All four, all in time."] : app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Perfect day'")).firstMatch, 8, "perfect day")
        photo("10-perfect-day")
        XCTAssertTrue(app.descendants(matching: .any)["1-day streak"].exists, "streak of one")

        // Everything survives a restart.
        app.terminate()
        app.launch()
        wait(app.descendants(matching: .any)["1-day streak"], 10, "streak after a restart")
        app.tabBars.buttons["History"].tap()
        photo("11-history")
    }

    /// The countdown on the Lock Screen, and its buttons, with the app closed.
    func testLockScreenCountdown() {
        app.launchArguments = hours + ["-resetData", "1"]
        app.launch()
        wait(app.buttons["Get started"]).tap()
        wait(app.buttons["Continue"]).tap()
        wait(app.buttons["Not now"]).tap()
        wait(app.buttons["Turn on reminders"])
        app.buttons["Not now"].tap()
        wait(app.buttons["Morning brush"])
        sleep(3)
        XCUIDevice.shared.press(.home)
        sleep(1)
        photo("lock-0-home-1s")
        sleep(4)
        photo("lock-0-home-5s")
        text("home-tree", springboard.debugDescription)
        app.terminate()

        let lock = NSSelectorFromString("pressLockButton")
        XCUIDevice.shared.perform(lock)
        sleep(2)
        XCUIDevice.shared.perform(lock)
        sleep(2)
        photo("lock-1-screen")
        // iOS asks once whether the app may show countdowns.
        let allow = springboard.buttons["Allow"]
        // The first drawing of a new widget extension takes up to a minute on a slow test Mac.
        if allow.waitForExistence(timeout: 120) { allow.tap() }

        wait(springboard.buttons["Brush"], 30, "countdown button on the Lock Screen").tap()
        let tapped = Date()
        let brushed = springboard.descendants(matching: .any).matching(NSPredicate(format: "label == 'Brushed'")).firstMatch
        wait(brushed, 60, "the countdown should show the logged task")
        text("seconds-until-brushed", String(format: "%.1f", Date().timeIntervalSince(tapped)))
        sleep(2)
        photo("lock-2-brushed")
        XCTAssertNotEqual(app.state, .runningForeground, "the button must not open the app")

        // Both done: nothing is left to count down to.
        springboard.buttons["Floss"].tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: brushed)
        waitForExpectations(timeout: 60)
        photo("lock-3-finished")
        waitUntilHandled("lock-button")

        app.launchArguments = []
        app.launch()
        let morning = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Morning. Done in time'")).firstMatch
        wait(morning, 15, "both logged in time from the Lock Screen")
        photo("lock-4-app")
    }

    func testTimer() {
        app.launchArguments = ["-demo", "missed"]
        app.launch()
        wait(app.buttons["Night brush"])
        app.launchArguments = ["-demo", "asleep"]
        app.launch()
        wait(app.buttons["Start two-minute brush"]).tap()
        wait(app.buttons["Start"]).tap()
        wait(app.buttons["Pause"]).tap()
        wait(app.buttons["Resume"]).tap()
        photo("timer-running")
        let logged = app.buttons["Done"]
        wait(logged, 135, "two minutes")
        photo("timer-finished")
        logged.tap()
        let brush = app.buttons["Morning brush"]
        wait(brush)
        XCTAssertTrue((brush.value as? String ?? "").hasPrefix("Done"), "brushing logged by the timer")
    }

    private func allowHealth() {
        // Apple's own permission sheet. Its wording differs a little between iOS versions.
        let all = app.descendants(matching: .any).matching(NSPredicate(format: "label IN {'Turn On All', 'Turn All Categories On', 'Turn All On'}")).firstMatch
        if all.waitForExistence(timeout: 20) { all.tap() }
        photo("health-permission")
        for name in ["Allow", "Continue", "Done"] {
            let button = app.buttons[name]
            if button.waitForExistence(timeout: 4), button.isEnabled { button.tap(); break }
        }
    }
}
