import ActivityKit
import SwiftUI
import WidgetKit

struct CountdownLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CountdownAttributes.self) { context in
            CountdownBanner(attributes: context.attributes, state: context.state, isOver: context.isStale)
                .activityBackgroundTint(.clear)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    SkyMarker(routine: context.attributes.routine, size: 26).padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    HStack(spacing: 4) {
                        Image(systemName: "flame.fill").foregroundStyle(Theme.sun)
                        Text("\(context.attributes.streak)")
                    }
                    .font(.rounded(18, .bold))
                    .padding(.trailing, 6)
                }
                DynamicIslandExpandedRegion(.center) {
                    CountdownText(state: context.state, isOver: context.isStale)
                        .font(.rounded(28, .bold))
                        .multilineTextAlignment(.center)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if !context.isStale {
                        CountdownButtons(attributes: context.attributes, state: context.state)
                    }
                }
            } compactLeading: {
                symbol(context.attributes.routine)
            } compactTrailing: {
                CountdownText(state: context.state, isOver: context.isStale)
                    .font(.rounded(14, .bold))
                    .frame(maxWidth: 58)
            } minimal: {
                symbol(context.attributes.routine)
            }
        }
    }

    private func symbol(_ routine: Routine) -> some View {
        Image(systemName: routine == .morning ? "sun.max.fill" : "moon.fill")
            .foregroundStyle(routine == .morning ? Theme.sun : Theme.moon)
            .accessibilityLabel(routine == .morning ? "Morning brushing" : "Night brushing")
    }
}
