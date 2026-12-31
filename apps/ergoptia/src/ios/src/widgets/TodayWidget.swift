// apps/ergoptia/src/ios/src/widgets/TodayWidget.swift

import KeyboardCore
import SwiftUI
import WidgetKit

/// The figures of today, or why there are none.
struct TodayWidget: Widget {
	var body: some WidgetConfiguration {
		StaticConfiguration(kind: "today", provider: Moments()) { TodayView(moment: $0) }
			.configurationDisplayName("Aujourd’hui")
			.supportedFamilies([.systemSmall, .systemMedium])
	}
}

private struct TodayView: View {
	let moment: Moment

	var body: some View {
		VStack(alignment: .leading) {
			if moment.told.knowsToday, let statistics = moment.told.statistics {
				let today = statistics.sum(days: 1, until: moment.date)
				Text(Texts.Keyboard.perMinute.replacingOccurrences(of: "{count}", with: "\(Int(today.speed.rounded()))"))
					.font(.headline)
			} else {
				Text(Texts.Statistics.needsAccess).font(.caption)
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
		.onWidgetGround()
	}
}

extension View {
	/// The ground of a widget: from iOS 17 the system takes it away in StandBy, on the lock screen and in its tinted look.
	@ViewBuilder
	func onWidgetGround() -> some View {
		if #available(iOS 17, *) {
			containerBackground(.background, for: .widget)
		} else {
			padding().background()
		}
	}
}
