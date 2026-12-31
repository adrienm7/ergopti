// apps/ergoptia/src/ios/src/shared/KeyFonts.swift

import CoreText
import KeyboardCore
import UIKit

/// The fonts of the keys as iOS opens them. A letter that a font lacks is drawn by iOS with its own.
enum KeyFonts {
	/// A font of iOS that looks written by hand.
	private static let handwritten = (plain: "Noteworthy-Light", bold: "Noteworthy-Bold")

	/// The fonts of the application, in the order of the shared catalog.
	static let carried: [KeyFont.Carried] = {
		do {
			return try KeyFont.catalog(json: Data(contentsOf: Store.resources.appendingPathComponent("fonts.json")))
		} catch { fatalError("no fonts: \(error)") }
	}()

	/// The families of the phone that have our letters.
	static let phone: [String] = UIFont.familyNames.sorted().filter { family in
		guard let name = UIFont.fontNames(forFamilyName: family).first else { return false }
		var letter = Array("a".utf16)
		var glyph = [CGGlyph](repeating: 0, count: letter.count)
		return CTFontGetGlyphsForCharacters(CTFontCreateWithName(name as CFString, 12, nil), &letter, &glyph, letter.count)
	}

	/// The files that this process already opened, each with the name of its font.
	@MainActor private static var opened: [URL: String] = [:]

	/// Opens a font file for this process, and gives its name; nil when it holds none.
	@MainActor private static func open(_ file: URL) -> String? {
		if let name = opened[file] { return name }
		guard let all = CTFontManagerCreateFontDescriptorsFromURL(file as CFURL) as? [CTFontDescriptor], let first = all.first,
			let name = CTFontDescriptorCopyAttribute(first, kCTFontNameAttribute) as? String
		else { return nil }
		// A font already known, as one of the phone, is refused here and found by its name all the same.
		CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
		opened[file] = name
		return name
	}

	/// The font of this choice; that of the phone for one that is no longer there.
	@MainActor static func font(_ id: String, size: CGFloat, isHeavy: Bool) -> UIFont {
		let weight: UIFont.Weight = isHeavy ? .bold : .regular
		let system = UIFont.systemFont(ofSize: size, weight: weight)
		func designed(_ design: UIFontDescriptor.SystemDesign) -> UIFont {
			system.fontDescriptor.withDesign(design).map { UIFont(descriptor: $0, size: size) } ?? system
		}
		func heavy(_ font: UIFont?) -> UIFont {
			guard let font else { return system }
			guard isHeavy, let bold = font.fontDescriptor.withSymbolicTraits(.traitBold) else { return font }
			return UIFont(descriptor: bold, size: size)
		}
		switch KeyFont(id, carried: carried) {
		case .style(.plain): return system
		case .style(.narrow): return UIFont.systemFont(ofSize: size, weight: weight, width: .condensed)
		case .style(.serif): return designed(.serif)
		case .style(.monospace): return designed(.monospaced)
		case .style(.casual): return UIFont(name: isHeavy ? handwritten.bold : handwritten.plain, size: size) ?? system
		case .carried(let font):
			let file = Store.resources.appendingPathComponent("fonts").appendingPathComponent("\(font.id).ttf")
			return heavy(open(file) == nil ? nil : UIFont(name: font.postscript, size: size))
		case .phone(let family):
			return heavy(UIFont.fontNames(forFamilyName: family).isEmpty ? nil : UIFont(descriptor: .init(fontAttributes: [.family: family]), size: size))
		case .own: return heavy(open(Store.fontFile).flatMap { UIFont(name: $0, size: size) })
		}
	}

	/// Whether a font drawn bold is still thin: it came in one weight, and its lines must be thickened.
	static func isThin(_ font: UIFont, isHeavy: Bool) -> Bool { isHeavy && !font.fontDescriptor.symbolicTraits.contains(.traitBold) }

	/// Keeps a font file of the user where the keyboard reads it.
	@MainActor static func keep(_ file: URL) throws {
		let isLent = file.startAccessingSecurityScopedResource()
		defer { if isLent { file.stopAccessingSecurityScopedResource() } }
		let data = try Data(contentsOf: file)
		guard CTFontManagerCreateFontDescriptorFromData(data as CFData) != nil else { throw CocoaError(.fileReadCorruptFile) }
		CTFontManagerUnregisterFontsForURL(Store.fontFile as CFURL, .process, nil)
		opened[Store.fontFile] = nil
		try data.write(to: Store.fontFile, options: .atomic)
	}
}
