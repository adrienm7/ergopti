// apps/ergoptia/src/ios/tests/unit/Fixtures.swift

import ErgoptiDictionary
import Foundation
import XCTest

@testable import KeyboardCore

/// What the build wrote in out/ (make-resources.mjs), which the tests read as the keyboard does.
enum Fixtures {
	static let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
		.deletingLastPathComponent().appendingPathComponent("out")
	static let resources = out.appendingPathComponent("resources")

	static func text(_ path: String) throws -> String {
		try String(contentsOf: resources.appendingPathComponent(path), encoding: .utf8)
	}

	static func layout(_ id: String) throws -> Layout {
		try Layout(id: id, json: Data(contentsOf: resources.appendingPathComponent("layouts/\(id).json")))
	}

	static func hotstrings(_ families: [String]) throws -> Hotstrings {
		let hotstrings = Hotstrings()
		for family in families { try hotstrings.add(lines: text("hotstrings/\(family).tsv")) }
		return hotstrings
	}

	static func usualFamilies() throws -> [String] {
		let all = try JSONDecoder().decode([String: Bool].self, from: Data(text("families.json").utf8))
		// The order of the file, which decides between equals: JSONDecoder does not keep it.
		let file = try text("families.json")
		return all.filter(\.value).keys.sorted { file.range(of: "\"\($0)\"")!.lowerBound < file.range(of: "\"\($1)\"")!.lowerBound }
	}

	static func words(learned: String = "") throws -> WordService {
		try WordService(
			charset: text("words/charset.txt"), rules: text("words/context.toml"),
			images: ["fr", "en"].map { try WordFile(path: resources.appendingPathComponent("words/\($0).words").path) },
			offered: ["fr"], strength: .normal, learned: learned)
	}
}

/// A field as an app holds it: it removes whole characters, as UIKit does.
final class Field: TextTarget {
	var before = ""
	var after = ""

	func insert(_ text: String) { before += text }
	func deleteBackward() { _ = before.popLast() }

	func move(_ characters: Int) {
		let text = before + after
		let at = text.index(text.startIndex, offsetBy: before.count + characters)
		(before, after) = (String(text[..<at]), String(text[at...]))
	}
}
