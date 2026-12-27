// apps/ergoptia/src/ios/src/shared/Look.swift

import KeyboardCore
import UIKit

extension UIColor {
	convenience init(_ tone: Tone) { self.init(red: tone.red, green: tone.green, blue: tone.blue, alpha: 1) }
}

/// The colors and sizes of the screen, from the settings.
struct Look {
	/// How a key that writes is drawn.
	enum Shape: String {
		case relief, flat, outline, bare
	}

	let palette: Palette
	let shape: Shape
	let keyHeight: CGFloat
	let padHeight: CGFloat
	let barHeight: CGFloat
	/// The space between two keys, and between two rows.
	let space: CGFloat
	let lines: CGFloat
	let corner: CGFloat
	let edgeWidth: CGFloat
	/// The size of the letters, 1 being the usual one.
	let scale: CGFloat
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

	@MainActor
	init(_ settings: Settings, isDark: Bool) {
		func length(_ id: String) -> CGFloat { CGFloat(settings.number(id)) }
		var edge: Palette.Edge = settings.choice("edge")
		if edge == .auto, UIAccessibility.isDarkerSystemColorsEnabled { edge = .strong }
		palette = Palette(
			settings.choice("theme"), settings.choice("style"), star: settings.choice("starStyle"),
			enter: settings.choice("enterColor"), edge: edge, commands: settings.number("commands"),
			vivid: settings.number("vivid"), isDark: isDark)
		shape = settings.choice("look")
		(keyHeight, padHeight, barHeight) = (length("height"), length("padHeight"), length("barHeight"))
		(space, lines, corner, edgeWidth) = (length("space"), length("lines"), length("round"), length("edgeWidth"))
		scale = length("text") / 100
		(isHeavy, isCapital) = (settings.flag("heavy"), settings.flag("capitals"))
		(hasBumps, hasBubble) = (settings.flag("bumps"), settings.flag("bubble"))
		(hasShiftCorners, hasAltgrCorners) = (settings.flag("cornerShift"), settings.flag("cornerAlt"))
		hasBothCorners = settings.flag("cornerBoth")
		glowsAlways = settings.text("glowWhen") == "always"
		glowTurn = Double(settings.number("glowTurn"))
		glowForce = Double(settings.number("glowForce")) / 100
	}
}

/// The sign and the spoken name of the keys that write no letter.
enum KeySign {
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
		case .copy: return "doc.on.doc"
		case .paste: return "doc.on.clipboard.fill"
		case .cut: return "scissors"
		case .hands: return "rectangle.split.2x1"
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

	/// What a screen reader says.
	static func name(_ kind: KeyKind) -> String {
		switch kind {
		case .character, .text: return ""
		case .space: return "Espace"
		case .back: return "Effacer"
		case .word: return "Effacer un mot"
		case .shift: return "Majuscule"
		case .alt: return "AltGr"
		case .page: return "Chiffres et signes"
		case .emoji: return "Emojis"
		case .star: return "Touche magique"
		case .enter: return "Entrée"
		case .globe: return "Changer de clavier"
		case .left: return "Curseur à gauche"
		case .right: return "Curseur à droite"
		case .hide: return "Fermer le clavier"
		case .tab: return "Tabulation"
		case .clips: return "Presse-papiers"
		case .settings: return "Réglages du clavier"
		case .layouts: return "Choix de la disposition"
		case .undo: return "Annuler"
		case .copy: return "Copier"
		case .paste: return "Coller"
		case .cut: return "Couper"
		case .delete: return "Supprimer après le curseur"
		case .deleteWord: return "Supprimer le mot suivant"
		case .up: return "Curseur en haut"
		case .down: return "Curseur en bas"
		case .hands: return "Deux mains ou fusionné"
		case .caps: return "Verrouiller les majuscules"
		case .wordLeft: return "Mot précédent"
		case .wordRight: return "Mot suivant"
		}
	}
}
