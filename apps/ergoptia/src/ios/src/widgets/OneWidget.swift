// apps/ergoptia/src/ios/src/widgets/OneWidget.swift

import AppIntents
import SwiftUI
import WidgetKit

/// Tells one widget of the catalog from the others: iOS wants a type for each.
protocol WidgetName {
	static var id: String { get }
}

extension WidgetConfiguration {
	/// The name, the sizes and what the gallery of iOS says of a widget.
	fileprivate func listed(_ id: String) -> some WidgetConfiguration {
		do {
			let (say, row) = (try WidgetFiles.say(), try WidgetFiles.catalog().row(id))
			return configurationDisplayName(Text(verbatim: say("name.\(id)"))).description(Text(verbatim: say("about.\(id)")))
				.supportedFamilies(WidgetSize.all(row).map(\.family))
		} catch { fatalError("the widgets cannot read what the app carries: \(error)") }
	}
}

struct PlainWidget<Name: WidgetName>: Widget {
	var body: some WidgetConfiguration {
		StaticConfiguration(kind: Name.id, provider: PlainMoments(choice: WidgetChoice(Name.id))) { MomentView(moment: $0) }.listed(Name.id)
	}
}

@available(iOS 17, *)
struct ChosenWidget<Name: WidgetName, Menu: WidgetConfigurationIntent & WidgetMenu>: Widget {
	var body: some WidgetConfiguration {
		AppIntentConfiguration(kind: Name.id, intent: Menu.self, provider: ChosenMoments<Menu>(choice: WidgetChoice(Name.id))) {
			MomentView(moment: $0)
		}
		.listed(Name.id)
	}
}

extension WidgetSize {
	var family: WidgetFamily {
		switch self {
		case .inline: return .accessoryInline
		case .circle: return .accessoryCircular
		case .bar: return .accessoryRectangular
		case .small: return .systemSmall
		case .medium: return .systemMedium
		case .large: return .systemLarge
		case .extra: return .systemExtraLarge
		}
	}

	init(_ family: WidgetFamily) { self = WidgetSize.allCases.first { $0.family == family } ?? .small }
}

/// A widget on the home screen, on the lock screen or in StandBy.
struct MomentView: View {
	let moment: Moment
	@Environment(\.widgetFamily) private var family
	@Environment(\.colorScheme) private var scheme
	@Environment(\.widgetRenderingMode) private var mode

	var body: some View {
		let size = WidgetSize(family)
		let page = moment.faces.page(moment.choice, size)
		// Where iOS takes the colors away, each part keeps only how opaque it is.
		let tones = mode == .fullColor && !size.isOnLockScreen ? moment.faces.tones(moment.choice, isDark: scheme == .dark) : nil
		let paint = WidgetPaint(tones: tones, catalog: moment.faces.catalog)
		touched(page, WidgetPageView(page: page, size: size, paint: paint, look: moment.faces.look))
			.privacySensitive(page.isPrivate)
			.onGround(paint, size)
	}

	/// What a touch beside the buttons does: the app opens, or iOS 17 changes the theme by itself.
	@ViewBuilder
	private func touched(_ page: WidgetPage, _ view: WidgetPageView) -> some View {
		switch page.link {
		case .wear, .type:
			if #available(iOS 17, *) { Touchable(link: page.link) { view } } else { view.widgetURL(URL(string: page.link.address)) }
		case .open, .copy: view.widgetURL(URL(string: page.link.address))
		}
	}
}

extension View {
	/// The ground of a widget: from iOS 17 the system takes it away in StandBy, on the lock screen and in its tinted look.
	@ViewBuilder
	fileprivate func onGround(_ paint: WidgetPaint, _ size: WidgetSize) -> some View {
		if #available(iOS 17, *) {
			containerBackground(for: .widget) {
				if size == .circle { AccessoryWidgetBackground() } else if !size.isOnLockScreen { Rectangle().fill(paint.ground) }
			}
		} else if size == .circle {
			background { AccessoryWidgetBackground() }
		} else if size.isOnLockScreen {
			self
		} else {
			padding().background { Rectangle().fill(paint.ground) }
		}
	}
}
