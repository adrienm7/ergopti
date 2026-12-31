// apps/ergoptia/src/ios/src/shared/Look.swift

import KeyboardCore
import UIKit

extension UIColor {
	convenience init(_ tone: Tone) { self.init(red: tone.red, green: tone.green, blue: tone.blue, alpha: 1) }
}

/// The colors and sizes of the screen, from the settings.
struct Look {
	/// How the digits of a field of numbers are drawn.
	enum PadShape: String {
		case keys, round, bare
	}

	let palette: Palette
	let padShape: PadShape
	private let face: String
	/// The room between two letters, for each unit of their size.
	let space: CGFloat
	/// Whether each digit of the pad shows the letters of a telephone. Telephone fields themselves have the pad of iOS.
	let hasPadLetters: Bool
	let shape: KeyLook
	let outline: KeyOutline
	let motion: KeyMotion.Kind
	let sizes: Sizes
	var barHeight: CGFloat { sizes.hasBar ? sizes.barHeight : 0 }
	/// The space between two keys, and between two rows.
	var space: CGFloat { sizes.space }
	var lines: CGFloat { sizes.lines }
	let corner: CGFloat
	/// That of the offers of the bar.
	let tipCorner: CGFloat
	let edgeWidth: CGFloat
	/// The size of the letters, 1 being the usual one.
	var scale: CGFloat { sizes.text }
	let isHeavy: Bool
	let isCapital: Bool
	let hasBumps: Bool
	let hasShiftCorners: Bool
	let hasAltgrCorners: Bool
	let hasBothCorners: Bool
	let hasBubble: Bool
	/// Whether the star glows all the time, or only while it would write a hotstring.
	let glowsAlways: Bool
	/// A full turn of the glow, in seconds, and its strength.
	let glowTurn: Double
	let glowForce: Double
	/// Whether nothing moves by itself: the battery is low.
	let isCalm: Bool
	/// Whether a picture stands behind the keys, how much it is darkened, and how much of the keys hides it.
	let hasPicture: Bool
	let veil: CGFloat
	let solid: CGFloat

	@MainActor
	init(_ settings: Settings, sizes: Sizes, isDark: Bool, isCalm: Bool = false) {
		(self.sizes, self.isCalm) = (sizes, isCalm)
		func length(_ id: String) -> CGFloat { CGFloat(settings.number(id)) }
		hasPicture = !settings.text("back").isEmpty
		veil = length("veil") / 100
		// Who asks iOS for less transparency or more contrast gets whole keys, whatever stands behind them.
		let isWhole = !hasPicture || UIAccessibility.isReduceTransparencyEnabled || UIAccessibility.isDarkerSystemColorsEnabled
		solid = isWhole ? 1 : length("solid") / 100
		palette = Palette(settings, isDark: isDark, needsStrongEdge: UIAccessibility.isDarkerSystemColorsEnabled)
		(shape, outline, motion) = (settings.choice("look"), settings.choice("keyShape"), settings.choice("keyMotion"))
		(padShape, face) = (settings.choice("padShape"), settings.text("font"))
		space = length("letterSpace") / 100
		hasPadLetters = settings.text("padLetters") == "always"
		(corner, edgeWidth) = (length("round"), length("edgeWidth"))
		tipCorner = settings.flag("tipAsKeys") ? corner : length("tipRound")
		(isHeavy, isCapital) = (settings.flag("heavy") || UIAccessibility.isBoldTextEnabled, settings.flag("capitals"))
		(hasBumps, hasBubble) = (settings.flag("bumps"), settings.flag("bubble"))
		(hasShiftCorners, hasAltgrCorners) = (settings.flag("cornerShift"), settings.flag("cornerAlt"))
		hasBothCorners = settings.flag("cornerBoth")
		glowsAlways = settings.text("glowWhen") == "always"
		glowTurn = Double(settings.number("glowTurn"))
		glowForce = Double(settings.number("glowForce")) / 100
	}

	/// The color of a key that lets the picture through.
	func seen(_ tone: Tone) -> UIColor { UIColor(tone).withAlphaComponent(solid) }

	/// How much larger than usual iOS writes, as its user asked.
	@MainActor static var grown: Double { Double(UIFontMetrics.default.scaledValue(for: 100)) / 100 }

	/// The font of a text beside the keys: it follows the size asked of iOS, as far as a line of the keyboard holds it.
	@MainActor static func text(_ size: CGFloat, _ weight: UIFont.Weight = .regular) -> UIFont { .systemFont(ofSize: tall(size), weight: weight) }

	/// A length that follows the size of the texts.
	@MainActor static func tall(_ length: CGFloat) -> CGFloat { length * CGFloat(min(max(1, grown), Tuning.Access.mostGrown)) }

	/// The font of what is written on the keys.
	@MainActor func font(_ size: CGFloat) -> UIFont { KeyFonts.font(face, size: size, isHeavy: isHeavy) }

	/// Words of the keyboard, in the font of the keys and with the room asked between their letters.
	@MainActor func written(_ text: String, _ size: CGFloat, _ attributes: [NSAttributedString.Key: Any] = [:]) -> NSMutableAttributedString {
		let font = font(size)
		let words = NSMutableAttributedString(string: text, attributes: attributes.merging([.font: font]) { $1 })
		// A font that came in one weight has no bold: its lines are thickened.
		if KeyFonts.isThin(font, isHeavy: isHeavy) { words.addAttribute(.strokeWidth, value: Tuning.Fonts.thickened, range: NSRange(location: 0, length: words.length)) }
		// None after the last letter, which would stand off the middle of its key.
		let spaced = NSRange(text.startIndex..<(text.index(text.endIndex, offsetBy: -1, limitedBy: text.startIndex) ?? text.startIndex), in: text)
		if space != 0 { words.addAttribute(.kern, value: space * size, range: spaced) }
		return words
	}
}

/// The sign and the spoken name of the keys that write no letter.
enum KeySign {
	/// The key of the space, where its name has no room.
	static let space = "␣"

	static func symbol(_ kind: KeyKind, isActive: Bool, isLocked: Bool) -> String? {
		switch kind {
		case .shift: return isLocked ? "capslock.fill" : isActive ? "shift.fill" : "shift"
		case .caps: return isActive ? "capslock.fill" : "capslock"
		case .back: return "delete.left"
		case .delete: return "delete.right"
		case .enter: return "return.left"
		case .emoji: return "face.smiling"
		case .globe: return "globe"
		case .left: return "arrow.left"
		case .right: return "arrow.right"
		case .up: return "arrow.up"
		case .down: return "arrow.down"
		case .wordLeft: return "arrow.left.to.line"
		case .wordRight: return "arrow.right.to.line"
		case .hide: return "keyboard.chevron.compact.down"
		case .tab: return "arrow.right.to.line.compact"
		case .clips: return "doc.on.clipboard"
		case .settings: return "gearshape"
		case .layouts: return "keyboard"
		case .undo: return "arrow.uturn.backward"
		case .redo: return "arrow.uturn.forward"
		case .speak: return "speaker.wave.2"
		case .copy: return "doc.on.doc"
		case .paste: return "doc.on.clipboard.fill"
		case .cut: return "scissors"
		case .hands: return "rectangle.split.2x1"
		case .stand: return "keyboard.onehanded.left"
		case .quiet: return isActive ? "hand.raised.fill" : "hand.raised"
		case .character, .text, .space, .star, .alt, .page, .word, .deleteWord: return nil
		}
	}

	/// What is written on a key that has no symbol.
	static func text(_ kind: KeyKind, _ page: Page) -> String? {
		switch kind {
		case .star: return Hotstrings.magic
		case .page: return page == .letters ? "?123" : "abc"
		default: return nil
		}
	}

	/// The signs drawn for what cannot be seen, which a screen reader would pass over.
	private static let unseen = ["⍽": "Espace insécable", "␣": "Espace", "◌": "Touche morte"]

	/// What a screen reader says of a text drawn on a key.
	static func spoken(_ drawn: String) -> String { unseen[drawn] ?? drawn }

	/// What a screen reader says.
	static func name(_ kind: KeyKind) -> String {
		switch kind {
		case .character, .text: return ""
		case .space: return "Espace"
		case .back: return "Effacer"
		case .word: return Texts.Keyboard.deleteOneWord
		case .shift: return "Majuscule"
		case .alt: return "AltGr"
		case .page: return Texts.Keyboard.signsPage
		case .emoji: return "Emojis"
		case .star: return "Touche magique"
		case .enter: return "Entrée"
		case .globe: return Texts.Keyboard.next
		case .left: return "Curseur à gauche"
		case .right: return "Curseur à droite"
		case .hide: return "Fermer le clavier"
		case .tab: return "Tabulation"
		case .clips: return "Presse-papiers"
		case .settings: return "Réglages du clavier"
		case .layouts: return "Choix de la disposition"
		case .undo: return "Annuler"
		case .redo: return "Rétablir"
		case .speak: return "Lire à voix haute"
		case .copy: return "Copier"
		case .paste: return "Coller"
		case .cut: return "Couper"
		case .delete: return "Supprimer après le curseur"
		case .deleteWord: return "Supprimer le mot suivant"
		case .up: return "Curseur en haut"
		case .down: return "Curseur en bas"
		case .hands: return "Deux mains ou fusionné"
		case .stand: return "À une main"
		case .quiet: return "Laisser mon texte tranquille"
		case .caps: return "Verrouiller les majuscules"
		case .wordLeft: return "Mot précédent"
		case .wordRight: return "Mot suivant"
		}
	}
}
