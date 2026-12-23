import Combine
import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("appearance") private var appearance = Appearance.system.rawValue
    @State private var tab = RootView.firstTab

    private let dayCheck = Timer.publish(every: 15, on: .main, in: .common).autoconnect()

    enum Tab: String { case today, history, settings }

    private static var firstTab: Tab {
        #if DEBUG
        return Demo.tab
        #else
        return .today
        #endif
    }

    var body: some View {
        #if DEBUG
        switch Demo.name {
        case "widgets": WidgetGallery()
        case "timer": TimerView(session: TimerSession(routine: .morning, day: model.today))
        case "nighttimer": TimerView(session: TimerSession(routine: .night, day: model.today))
        default: content
        }
        #else
        content
        #endif
    }

    private var content: some View {
        Group {
            if model.isSetUp {
                TabView(selection: $tab) {
                    TodayView()
                        .tabItem { Label("Today", systemImage: "sun.horizon.fill") }
                        .tag(Tab.today)
                    HistoryView()
                        .tabItem { Label("History", systemImage: "calendar") }
                        .tag(Tab.history)
                    SettingsView()
                        .tabItem { Label("Settings", systemImage: "slider.horizontal.3") }
                        .tag(Tab.settings)
                }
            } else {
                SetUpView()
            }
        }
        .tint(Theme.mint)
        .fontDesign(.rounded)
        .preferredColorScheme(Appearance(rawValue: appearance)?.colorScheme)
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { Task { await model.becameActive() } }
        }
        .onReceive(dayCheck) { _ in model.refreshIfDayChanged() }
        .alert("Something went wrong", isPresented: showsError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private var showsError: Binding<Bool> {
        Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
    }
}
