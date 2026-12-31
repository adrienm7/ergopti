// apps/ergoptia/src/ios/src/widgets/AllWidgets.swift

import SwiftUI
import WidgetKit

/// Every widget of the app, in the order iOS lists them.
@main
struct AllWidgets: WidgetBundle {
	var body: some Widget {
		TodayWidget()
	}
}
