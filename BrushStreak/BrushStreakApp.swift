import SwiftUI
import UIKit
import UserNotifications

@main
struct BrushStreakApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(AppModel.shared)
        }
    }
}

/// Everything here runs during launch, because iOS may start the app in the background with no
/// window: to deliver a tapped notification action, or because new sleep data arrived.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        NotificationService.registerCategories()
        AppModel.shared.startSleepUpdates()
        LogTaskIntent.handler = { task, day in await AppModel.shared.logFromCountdown(task, on: day) }
        return true
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        // The timer screen gives its own feedback while the app is open.
        let isTimer = notification.request.identifier == NotificationService.timerID
        completionHandler(isTimer ? [] : [.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        let action = response.actionIdentifier
        let routine = (info[NotificationService.routineKey] as? String).flatMap(Routine.init(rawValue:))
        let day = (info[NotificationService.dayKey] as? String).flatMap { DayKey($0) }
        let deliveredAt = response.notification.date

        Task { @MainActor in
            if let routine {
                await AppModel.shared.handleNotification(action: action, routine: routine, day: day, deliveredAt: deliveredAt)
            }
            // Called last: iOS may suspend the app as soon as this runs.
            completionHandler()
        }
    }
}
