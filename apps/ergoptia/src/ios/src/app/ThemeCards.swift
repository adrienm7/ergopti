// apps/ergoptia/src/ios/src/app/ThemeCards.swift

import KeyboardCore
import SwiftUI

/// Draws the user's own keyboard, small, in each theme: one keyboard puts them all on in turn. The page asks for a card
/// once it comes into view, and the picture behind its keys is drawn aside.
@MainActor
final class ThemeCards {
	/// What the cards share. Another layout or another shape of the keys makes them all again.
	struct Base: Equatable {
		let settings: Settings
		let mode: Mode
		let screen: Screen
		let isDark: Bool

		init(_ settings: Settings, _ mode: Mode, _ screen: Screen, isDark: Bool) {
			var settings = settings
			// A card shows its theme alone, whatever the night or the user's picture puts on.
			for id in ["theme", "themeNight", "cHot", "back"] { settings.restore(id) }
			settings.forgetThemes()
			(self.settings, self.mode, self.screen, self.isDark) = (settings, mode, screen, isDark)
		}
	}

	private let target = NoText()
	private var base: Base?
	private var keys: KeyboardView?
	private let drawn = NSCache<NSString, UIImage>()

	init() { drawn.countLimit = Tuning.Themes.kept }

	/// The card of a theme, this wide; nil when the page left meanwhile.
	func card(_ theme: Palette.Ready, _ base: Base, width: CGFloat, scale: CGFloat) async -> UIImage? {
		if base != self.base {
			drawn.removeAllObjects()
			let keys = PreviewView.keys(base.settings, base.mode, base.screen, isDark: base.isDark, target)
			keys.frame = CGRect(x: 0, y: 0, width: base.screen.width, height: keys.idealHeight)
			(self.base, self.keys) = (base, keys)
		}
		let name = "\(theme.id) \(width)" as NSString
		if let kept = drawn.object(forKey: name) { return kept }
		guard let keys else { return nil }
		var settings = base.settings
		settings.wear(theme)
		var look = Look(settings, sizes: Sizes(settings, base.mode, screen: base.screen), isDark: base.isDark)
		let share = width / keys.bounds.width
		let size = CGSize(width: width, height: (keys.bounds.height * share).rounded())
		var picture: UIImage?
		if case .scene(let scene) = look.ground {
			do {
				guard let made = try await GroundView.scene(scene, size: size, scale: scale), !Task.isCancelled, self.keys === keys
				else { return nil }
				picture = made.picture
				look.backdrop = Backdrop(behind: made.behind, scale: scale * share, view: keys)
			} catch { Store.log.error("no picture for the theme \(theme.id): \(error)") }
		}
		// Nothing waits from here on: another card would put its own theme on the same keys.
		keys.look = look
		let image = ThemeCards.draw(keys, picture, size, scale: scale, share: share)
		drawn.setObject(image, forKey: name)
		return image
	}

	private static func draw(_ keys: KeyboardView, _ picture: UIImage?, _ size: CGSize, scale: CGFloat, share: CGFloat) -> UIImage {
		let format = UIGraphicsImageRendererFormat()
		(format.scale, format.opaque) = (scale, true)
		return UIGraphicsImageRenderer(size: size, format: format).image { context in
			let all = CGRect(origin: .zero, size: size)
			let palette = keys.look.palette
			let shades = [palette.top, palette.back].map { UIColor($0).cgColor } as CFArray
			if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: shades, locations: nil) {
				context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
			}
			picture?.draw(in: all)
			context.cgContext.scaleBy(x: share, y: share)
			keys.draw(keys.bounds)
		}
	}
}

/// The themes made by hand: their groups to choose from, a field that looks for one by its name, then the cards.
struct ReadyThemes: View {
	@EnvironmentObject private var model: AppModel
	@Environment(\.colorScheme) private var scheme
	@State private var kind = ThemeShelf.Kind.all
	@State private var sought = ""
	@State private var cards = ThemeCards()

	private var across: Int { max(Tuning.Themes.across, Int(model.screen.width) / Tuning.Themes.card) }

	var body: some View {
		let shelf = ThemeShelf(model.catalog, model.settings, show: kind, sought: sought, across: across)
		let base = ThemeCards.Base(model.settings, model.mode, model.screen, isDark: scheme == .dark)
		Group {
			TextField(Texts.Themes.search, text: $sought).autocorrectionDisabled().textInputAutocapitalization(.never)
				.accessibilityIdentifier("theme-search")
			chips(shelf)
			ForEach(shelf.sections) { section in
				heading(section)
				ForEach(Array(stride(from: 0, to: section.themes.count, by: across)), id: \.self) { first in
					HStack(alignment: .top, spacing: CGFloat(Tuning.Themes.gap) * 2) {
						ForEach(first..<first + across, id: \.self) { index in
							if index < section.themes.count {
								ThemeCard(theme: section.themes[index], base: base, cards: cards)
							} else {
								Color.clear.frame(maxWidth: .infinity)
							}
						}
					}
				}
			}
			if shelf.sections.isEmpty { Text(Texts.Themes.notFound).foregroundStyle(Color.beside) }
		}
		.listRowSeparator(.hidden)
		.buttonStyle(.borderless)
	}

	/// One chip for each group, on a line that slides.
	private func chips(_ shelf: ThemeShelf) -> some View {
		ScrollView(.horizontal, showsIndicators: false) {
			HStack(spacing: CGFloat(Tuning.Themes.gap)) {
				ForEach(shelf.chips) { chip in
					let isOn = chip.id == kind && sought.isEmpty
					Button {
						(kind, sought) = (chip.id, "")
					} label: {
						Text(chip.name).font(.subheadline.weight(.medium)).foregroundStyle(isOn ? Color(UIColor.systemBackground) : Color.primary)
							.padding(.horizontal, CGFloat(Tuning.Themes.gap) * 2).frame(minHeight: CGFloat(Tuning.Themes.touch))
							.background(isOn ? Color.primary : Color(UIColor.tertiarySystemFill), in: Capsule())
					}
					.accessibilityAddTraits(isOn ? .isSelected : [])
				}
			}
		}
		.accessibilityLabel(Texts.Themes.kinds)
	}

	private func heading(_ section: ThemeShelf.Section) -> some View {
		HStack {
			Text(section.name).font(.headline).accessibilityAddTraits(.isHeader)
			Spacer()
			if let whole = section.whole {
				Button(Texts.Themes.seeAll.with("count", whole)) { kind = section.id }
					.frame(minHeight: CGFloat(Tuning.Themes.touch))
					.accessibilityLabel("\(section.name) : \(Texts.Themes.seeAll.with("count", whole))")
			}
		}
	}
}

/// A theme on the user's own keyboard, over its name and its heart.
private struct ThemeCard: View {
	let theme: Palette.Ready
	let base: ThemeCards.Base
	let cards: ThemeCards
	@EnvironmentObject private var model: AppModel
	@Environment(\.displayScale) private var scale
	@State private var image: UIImage?

	/// What a card is drawn for.
	private struct Wanted: Equatable {
		let theme: String
		let base: ThemeCards.Base
		let width: CGFloat
	}

	var body: some View {
		let isWorn = model.settings.text("theme") == theme.id
		let isLiked = model.settings.likedThemes.contains(theme.id)
		let corner = CGFloat(Tuning.Themes.gap) * 1.5
		VStack(alignment: .leading, spacing: 0) {
			Button {
				model.settings.wear(theme)
			} label: {
				keyboard
					.clipShape(RoundedRectangle(cornerRadius: corner))
					// A white theme has no other edge on a white page.
					.overlay {
						RoundedRectangle(cornerRadius: corner)
							.strokeBorder(isWorn ? Color.accentColor : Color.beside, lineWidth: CGFloat(isWorn ? Tuning.Themes.ring : Tuning.Themes.line))
					}
			}
			.accessibilityLabel(theme.name).accessibilityAddTraits(isWorn ? .isSelected : []).accessibilityIdentifier("theme-\(theme.id)")
			HStack(spacing: 0) {
				Text(isWorn ? "✓ \(theme.name)" : theme.name).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
					.accessibilityHidden(true)
				Button {
					model.settings.like(theme, !isLiked)
				} label: {
					Image(systemName: isLiked ? "heart.fill" : "heart").foregroundStyle(isLiked ? Color.accentColor : Color.beside)
						.frame(width: CGFloat(Tuning.Themes.touch), height: CGFloat(Tuning.Themes.touch))
				}
				.accessibilityLabel((isLiked ? Texts.Themes.unlike : Texts.Themes.like).with("theme", theme.name))
				.accessibilityIdentifier("like-\(theme.id)")
			}
		}
		.frame(maxWidth: .infinity)
	}

	@ViewBuilder
	private var keyboard: some View {
		let palette = Palette(base.settings, wearing: theme.id, isDark: false, needsStrongEdge: false)
		Group {
			if let image { Image(uiImage: image).resizable().aspectRatio(contentMode: .fit) } else {
				Color(UIColor(palette.back)).aspectRatio(CGFloat(Tuning.Themes.usualRatio), contentMode: .fit)
			}
		}
		.background {
			GeometryReader { room in
				Color.clear.task(id: Wanted(theme: theme.id, base: base, width: room.size.width.rounded())) {
					let width = room.size.width.rounded()
					guard width > 0, let card = await cards.card(theme, base, width: width, scale: scale) else { return }
					image = card
				}
			}
		}
	}
}
