// apps/ergoptia/src/ios/tests/unit/ClipEmptyingTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// What the bin of the clipboard page empties, on both phones alike (clip_emptying.cases.json, which says how a case reads).
final class ClipEmptyingTests: XCTestCase {
	private struct Case: Decodable {
		let name: String
		let copies: [String]
		let steps: [Step]
	}
	private struct Step: Decodable {
		let done: String
		let left: [String]

		init(from decoder: Decoder) throws {
			var values = try decoder.unkeyedContainer()
			(done, left) = (try values.decode(String.self), try values.decode([String].self))
		}
	}

	private func clips(_ all: [Clips.Clip]) throws -> Clips {
		let settings = try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)))
		return try Clips(all, limits: .init(settings), rules: ClipRules(json: Data(Fixtures.text("clipboard.json").utf8)), now: 0)
	}

	func testTheSharedCases() throws {
		let file = Fixtures.out.appendingPathComponent("cases/clip_emptying.cases.json")
		let cases = try JSONDecoder().decode([String: [Case]].self, from: JSONSerialization.data(
			withJSONObject: ["cases": XCTUnwrap((JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])?["cases"])]))
		let all = try XCTUnwrap(cases["cases"])
		XCTAssertGreaterThan(all.count, 5)
		for one in all {
			var clips = try clips(one.copies.enumerated().map { i, text in
				var clip = Clips.Clip(text: text.replacingOccurrences(of: "*", with: ""), at: Double(-i))
				clip.isPinned = text.hasPrefix("*")
				return clip
			})
			for step in one.steps {
				switch step.done {
				case "empty": clips.clear()
				case "empty all": clips.clear(withPinned: true)
				case "undo": clips.restore()
				default: clips.add(String(step.done.dropFirst("copy ".count)), now: 1)
				}
				XCTAssertEqual(clips.all.map { ($0.isPinned ? "*" : "") + $0.text }, step.left, "\(one.name), \(step.done)")
			}
		}
	}

	/// The file of a picture stays as long as the picture may come back.
	func testTheFilesOfPicturesWait() throws {
		func picture(_ name: String, at: Double) -> Clips.Clip {
			Clips.Clip(text: "", at: at, picture: .init(file: name, type: "public.png", bytes: 1))
		}
		var pinned = picture("b.png", at: -1)
		pinned.isPinned = true
		var clips = try clips([picture("a.png", at: 0), pinned, Clips.Clip(text: "un", at: -2)])
		clips.clearPictures()
		XCTAssertEqual(clips.all.map(\.text), ["", "un"])
		XCTAssertEqual(clips.files, ["a.png", "b.png"])
		clips.restore()
		XCTAssertEqual(clips.all.count, 3)
		clips.clear()
		clips.settle()
		XCTAssertEqual(clips.files, ["b.png"])
		clips.restore()
		XCTAssertEqual(clips.all.count, 1, "too late")
	}
}
