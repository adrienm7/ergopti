// apps/ergoptia/src/ios/src/shared/Look.swift

import KeyboardCore
import UIKit

extension UIColor {
	convenience init(_ tone: Tone) { self.init(red: tone.red, green: tone.green, blue: tone.blue, alpha: 1) }
}

/// The colors and sizes of the screen, from the settings.
struct Look {
	/// The fonts both phones offer, by the name that Android gives them.
	private enum Face: String {
		case plain = "sans-serif"
		case narrow = "sans-serif-condensed"
		case serif, monospace, casual
	}

	/// How the digits of a field of numbers are drawn.
	enum PadShape: String {
		case keys, round, bare
	}

	/// A font of iOS that looks written by hand.
	private static let handwritten = (plain: "Noteworthy-Light", bold: "Noteworthy-Bold")

	private(set) var palette: Palette
	let padShape: PadShape
	private let face: Face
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
	/// What the user or the theme puts behind the keys, and how much a photo is darkened.
	let ground: Ground
	let veil: CGFloat
	/// The least of a key that hides the picture, which the user chooses for a photo; 1 when every key is whole.
	private let solid: CGFloat
	/// The picture as it is drawn. Until then the keys stand on the colors of the theme.
	var backdrop: Behind? {
		didSet {
			palette.behind = backdrop
			level = backdrop.map { palette.opacity(over: $0, from: Int(solid * 100)) } ?? 100
		}
	}
	/// How opaque every key is over it, in percent.
	private var level = 100

	enum Ground: Equatable {
		case colors, photo
		/// The picture of the wallpaper, laid as it is on the screen.
		case wallpaper(Wallpaper)
		/// The picture of the theme, by its name.
		case scene(String)
	}

	@MainActor
	init(_ settings: Settings, sizes: Sizes, isDark: Bool, isCalm: Bool = false) {
		(self.sizes, self.isCalm) = (sizes, isCalm)
		func length(_ id: String) -> CGFloat { CGFloat(settings.number(id)) }
		veil = length("veil") / 100
		// Who asks iOS for less transparency or more contrast gets whole keys, whatever stands behind them.
		let isWhole = UIAccessibility.isReduceTransparencyEnabled || UIAccessibility.isDarkerSystemColorsEnabled
		let plain = Palette(settings, isDark: isDark, needsStrongEdge: UIAccessibility.isDarkerSystemColorsEnabled)
		let hasPhoto = !settings.text("back").isEmpty
		ground = settings.hasWallpaper ? .wallpaper(Wallpaper(settings)) : hasPhoto ? .photo : plain.scene.isEmpty ? .colors : .scene(plain.scene)
		solid = isWhole || ground == .colors ? 1 : length(hasPhoto ? "solid" : "solidScene") / 100
		palette = solid == 1 ? plain : plain.overPicture()
		(shape, outline, motion) = (settings.choice("look"), settings.choice("keyShape"), settings.choice("keyMotion"))
		(padShape, face) = (settings.choice("padShape"), settings.choice("font"))
		hasPadLetters = settings.text("padLetters") == "always"
		(corner, edgeWidth) = (length("round"), length("edgeWidth"))
		tipCorner = settings.flag("tipAsKeys") ? corner : length("tipRound")
		(isHeavy, isCapital) = (settings.flag("heavy"), settings.flag("capitals"))
		(hasBumps, hasBubble) = (settings.flag("bumps"), settings.flag("bubble"))
		(hasShiftCorners, hasAltgrCorners) = (settings.flag("cornerShift"), settings.flag("cornerAlt"))
		hasBothCorners = settings.flag("cornerBoth")
		glowsAlways = settings.text("glowWhen") == "always"
		glowTurn = Double(settings.number("glowTurn"))
		glowForce = Double(settings.number("glowForce")) / 100
	}

	/// How opaque a part of a view is over the picture: that of the whole board, or more when what is written on it asks so.
	func opacity(fill: Tone, _ signs: [Tone]) -> CGFloat {
		guard solid < 1, let backdrop else { return 1 }
		return CGFloat(backdrop.opacity(fill: fill, signs, from: level)) / 100
	}

	/// The colors of the theme alone need nothing under a sign that has no key; a picture does.
	var needsPlates: Bool { backdrop != nil }

	/// The font of what is written on the keys.
	func font(_ size: CGFloat) -> UIFont {
		let system = UIFont.systemFont(ofSize: size, weight: isHeavy ? .bold : .regular)
		func designed(_ design: UIFontDescriptor.SystemDesign) -> UIFont {
			system.fontDescriptor.withDesign(design).map { UIFont(descriptor: $0, size: size) } ?? system
		}
		switch face {
		case .plain: return system
		case .narrow: return UIFont.systemFont(ofSize: size, weight: isHeavy ? .bold : .regular, width: .condensed)
		case .serif: return designed(.serif)
		case .monospace: return designed(.monospaced)
		case .casual: return UIFont(name: isHeavy ? Look.handwritten.bold : Look.handwritten.plain, size: size) ?? system
		}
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
