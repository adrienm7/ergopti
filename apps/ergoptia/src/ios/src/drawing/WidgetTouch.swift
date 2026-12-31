// apps/ergoptia/src/ios/src/drawing/WidgetTouch.swift

import AppIntents
#if !WIDGETS
	import KeyboardCore
#endif
import SwiftUI

// The app and its widgets both hold these: iOS runs one that opens the app in the app, and the others beside the widget.

/// The last touch of a widget that is for the app.
@MainActor
final class WidgetTouches: ObservableObject {
	static let shared = WidgetTouches()

	@Published var last: WidgetLink?
}

/// Opens the app on a page, or to copy a text: iOS lets no widget write in the pasteboard.
@available(iOS 17, *)
struct OpenFromWidget: AppIntent {
	static let title = LocalizedStringResource("page.title", table: "Widgets")
	static let openAppWhenRun = true
	static let isDiscoverable = false

	@Parameter(title: LocalizedStringResource("page.title", table: "Widgets")) var address: String

	init() {}

	init(_ link: WidgetLink) { address = link.address }

	@MainActor
	func perform() async throws -> some IntentResult {
		WidgetTouches.shared.last = WidgetLink(address: address)
		return .result()
	}
}

/// Changes the theme or the layout without opening the app.
@available(iOS 17, *)
struct ChangeFromWidget: AppIntent {
	static let title = LocalizedStringResource("name.themes", table: "Widgets")
	static let isDiscoverable = false

	@Parameter(title: LocalizedStringResource("name.themes", table: "Widgets")) var address: String

	init() {}

	init(_ link: WidgetLink) { address = link.address }

	func perform() async throws -> some IntentResult {
		if let link = WidgetLink(address: address) { try WidgetFiles.change(link) }
		return .result()
	}
}

/// Wears the theme after the one worn, which the Control Center does not know when it is drawn.
@available(iOS 17, *)
struct WearNextTheme: AppIntent {
	static let title = LocalizedStringResource("name.next_theme", table: "Widgets")

	func perform() async throws -> some IntentResult {
		try WidgetFiles.wearNext()
		return .result()
	}
}

/// Something of a widget that does what it says when it is touched.
struct Touchable<Content: View>: View {
	let link: WidgetLink
	@ViewBuilder let content: Content
	@Environment(\.isWidgetPicture) private var isPicture

	var body: some View {
		if isPicture {
			content
		} else if #available(iOS 17, *) {
			switch link {
			case .open, .copy: Button(intent: OpenFromWidget(link)) { content }.buttonStyle(.plain)
			case .wear, .type: Button(intent: ChangeFromWidget(link)) { content }.buttonStyle(.plain)
			}
		} else {
			// The app does it, since iOS 16 has no button here.
			Link(destination: URL(string: link.address)!) { content }
		}
	}
}

private struct WidgetPictureKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
	/// Whether the widget is a picture of the page of the app, where nothing is touched.
	var isWidgetPicture: Bool {
		get { self[WidgetPictureKey.self] }
		set { self[WidgetPictureKey.self] = newValue }
	}
}
