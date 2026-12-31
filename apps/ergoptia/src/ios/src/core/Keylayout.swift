// apps/ergoptia/src/ios/src/core/Keylayout.swift

import Foundation

/// Reads a layout the user brings: a .keylayout file of macOS, or the format of the library. The rules are those of the
/// Android keyboard, so that one file gives the same layout and the same name on both phones.
public enum LayoutFile {
	/// A layout with fewer keys than this could not write a word.
	private static let least = 20

	/// A layout in the format of the library.
	private struct Written: Encodable {
		let name: String
		let language: String
		let source: String
		var rows: [String: [String?]] = [:]
		var dead: [String: [String: String]] = [:]
	}

	/// - Returns: The name of the file to keep, and what to write in it.
	public static func read(_ file: Data) throws -> (id: String, json: Data) {
		let isJson = file.first { !" \t\r\n".utf8.contains($0) } == UInt8(ascii: "{")
		let json = isJson ? file : try JSONEncoder().encode(Keylayout.read(file))
		let layout: Layout
		do { layout = try Layout(id: "", json: json) } catch is DecodingError { throw KeyboardDataError("ce n’est pas une disposition") }
		guard layout.rows.count >= least else { throw KeyboardDataError("moins de \(least) touches lues") }
		return (id(layout.name), json)
	}

	/// The name of its file: that of the layout in plain letters, and a sign of its own when these do not say it all.
	static func id(_ name: String) -> String {
		let folded = String(String.UnicodeScalarView(
			name.decomposedStringWithCanonicalMapping.lowercased().unicodeScalars.filter { $0.properties.generalCategory != .nonspacingMark }))
		let plain = folded.replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
		let isWhole = plain.contains { $0 != "-" } && folded.unicodeScalars.allSatisfy { $0.isASCII || !$0.isLetterOrDigit }
		if isWhole { return Backup.ownLayout + plain }
		// The hash of Java, which Android names its file with.
		let sign = name.utf16.reduce(Int32(0)) { $0 &* 31 &+ Int32($1) }
		return "\(Backup.ownLayout)\(plain)-\(String(UInt32(bitPattern: sign), radix: 16))"
	}

	// ======= Keys =======

	private struct Keylayout {
		private static let deadMark = "\u{1}"
		private static let levels: [Set<String>] = [[], ["shift"], ["option"], ["shift", "option"]]
		/// The keys of a Mac by their number.
		private static let codes: [Int: String] = {
			let text = """
				10 Backquote 18 Digit1 19 Digit2 20 Digit3 21 Digit4 23 Digit5 22 Digit6 26 Digit7 28 Digit8 25 Digit9 29 Digit0 27 Minus \
				24 Equal 12 KeyQ 13 KeyW 14 KeyE 15 KeyR 17 KeyT 16 KeyY 32 KeyU 34 KeyI 31 KeyO 35 KeyP 33 BracketLeft 30 BracketRight \
				0 KeyA 1 KeyS 2 KeyD 3 KeyF 5 KeyG 4 KeyH 38 KeyJ 40 KeyK 37 KeyL 41 Semicolon 39 Quote 42 Backslash 50 IntlBackslash \
				6 KeyZ 7 KeyX 8 KeyC 9 KeyV 11 KeyB 45 KeyN 46 KeyM 43 Comma 47 Period 44 Slash 49 Space
				"""
			let words = text.split(separator: " ")
			return Dictionary(uniqueKeysWithValues: stride(from: 0, to: words.count, by: 2).map { (Int(words[$0])!, String(words[$0 + 1])) })
		}()

		private let file: MacLayout

		/// The mark of UTF-16, in the order of either kind of processor: old Macs wrote the other one.
		private static func text(_ file: Data) throws -> String {
			let start = Array(file.prefix(2))
			let isWide = start == [0xFF, 0xFE] || start == [0xFE, 0xFF]
			guard let text = String(data: file, encoding: isWide ? .utf16 : .utf8) else { throw KeyboardDataError("fichier illisible") }
			return text
		}

		static func read(_ file: Data) throws -> Written { Keylayout(file: try MacLayout(text(file))).written() }

		/// The rows of the four levels, and what each dead key makes of each letter.
		private func written() -> Written {
			let maps = Keylayout.levels.map(file.map)
			var written = Written(name: file.name.isEmpty ? "Sans nom" : file.name, language: "", source: "Importée")
			for (number, code) in Keylayout.codes {
				let values = maps.map { value(file.key($0, number)) }
				if values.contains(where: { $0 != nil }) { written.rows[code] = values }
			}
			for action in file.order.compactMap({ file.actions[$0] }) {
				guard let base = value(action) else { continue }
				for (state, when) in action.whens where state != MacLayout.neutral {
					if let out = value(when) { written.dead[state, default: [:]][base] = out }
				}
			}
			for (state, end) in file.terminators where Keylayout.isShown(end) && written.dead[state]?[" "] == nil {
				written.dead[state, default: [:]][" "] = end
			}
			return written
		}

		/// What a key writes where no dead key waits, or the dead key it is; nil for nothing.
		private func value(_ key: MacLayout.Key?) -> String? {
			if let output = key?.output { return Keylayout.isShown(output) ? output : nil }
			return key?.action.flatMap { file.actions[$0] }.flatMap(value)
		}

		private func value(_ action: MacLayout.Action) -> String? { action.whens[MacLayout.neutral].flatMap(value) }

		private func value(_ when: MacLayout.When) -> String? {
			if let output = when.output, Keylayout.isShown(output) { return output }
			return when.next.flatMap { $0.isEmpty ? nil : Keylayout.deadMark + $0 }
		}

		/// Whether this shows something: some files mark an unused key with a control character.
		private static func isShown(_ text: String) -> Bool {
			!text.isEmpty && !text.unicodeScalars.contains { $0.properties.generalCategory == .control }
		}
	}
}
