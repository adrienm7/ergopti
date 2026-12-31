// apps/ergoptia/src/ios/tests/unit/SignSpacesTests.swift

import XCTest

@testable import KeyboardCore

/// The no-break spaces beside the signs of French, as on the computers, which replay the same typography.cases.json.
final class SignSpacesTests: XCTestCase {
	private func with(_ text: String, _ edit: SignSpaces.Edit) -> String {
		XCTAssertTrue(text.hasSuffix(edit.erase), "\(text) ends with \(edit.erase)")
		return String(text.dropLast(edit.erase.count)) + edit.insert
	}

	/// The text that the keys leave; the file says what the three commands among them are.
	private func typed(_ keys: String, _ spacing: AutomaticSpace.Spacing) -> String {
		var signs = SignSpaces()
		var last: SignSpaces.Edit?
		var text = ""
		for key in keys.unicodeScalars {
			switch key {
			case "⏸": continue
			case "⎋":
				signs.forget()
				last = nil
			case "⌫":
				if let edit = last {
					text = with(text, SignSpaces.Edit(erase: edit.insert, insert: edit.erase))
					signs.undone(text)
				} else {
					text.removeLast()
					signs.erased()
				}
				last = nil
			default:
				let back = signs.settles(text, key)
				text = (back.map { with(text, $0) } ?? text) + String(key)
				last = back == nil ? signs.after(text, spacing) : nil
				if let last { text = with(text, last) }
			}
		}
		return text
	}

	/// Whether a case has the spaces of French, of France or of Canada, and nothing else of the typography.
	private func isOurs(_ settings: [String: Any]?) -> Bool {
		guard let settings, settings["spaces"] as? Bool == true else { return false }
		return ["apostrophe", "quotes", "ellipsis", "dashes"].allSatisfy { settings[$0] as? Bool == false }
	}

	func testEveryCaseOfTheComputers() throws {
		let all = try XCTUnwrap(JSONSerialization.jsonObject(with: Fixtures.sharedCases("typography.cases.json")) as? [String: Any])
		let played = try XCTUnwrap(all["vectors"] as? [[String: Any]]).filter { isOurs($0["settings"] as? [String: Any]) }
		XCTAssertGreaterThan(played.count, 20)
		var canadian = 0
		for one in played {
			let isCanadian = (one["settings"] as? [String: Any])?["language"] as? String == "fr-CA"
			canadian += isCanadian ? 1 : 0
			let spacing: AutomaticSpace.Spacing = isCanadian ? .canadian : .french
			XCTAssertEqual(typed(try XCTUnwrap(one["typed"] as? String), spacing), one["screen"] as? String, one["name"] as? String ?? "")
		}
		XCTAssertGreaterThan(canadian, 3)
		for group in ["neutral", "correct"] {
			let texts = try XCTUnwrap(all[group] as? [String])
			XCTAssertFalse(texts.isEmpty)
			for text in texts { XCTAssertEqual(typed(text, .french), text) }
		}
	}

	/// What the bar writes comes without a key: the sign before it is settled no more.
	func testTheTextChangedMeanwhile() {
		var signs = SignSpaces()
		XCTAssertNotNil(signs.after("oui ?", .french))
		XCTAssertNil(signs.settles("non", "v"))
	}

	/// Only the phones know the language of each sentence.
	func testTheSignsOfTheLanguageOnly() {
		XCTAssertEqual(typed("oui! non : « la »", .canadian), "oui! non\u{A0}: «\u{A0}la\u{A0}»")
		XCTAssertEqual(typed("yes ! no: « so » ", .none), "yes ! no: « so » ")
	}
}
