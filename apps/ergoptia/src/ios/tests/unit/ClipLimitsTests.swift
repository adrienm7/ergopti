// apps/ergoptia/src/ios/tests/unit/ClipLimitsTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The private copies and the pictures: what is hidden, what is refused, and what is forgotten when it is asked.
final class ClipLimitsTests: XCTestCase {
	private func rules() throws -> ClipRules { try ClipRules(json: Data(Fixtures.text("clipboard.json").utf8)) }

	private func clips(_ change: (inout Settings) -> Void = { _ in }) throws -> Clips {
		var settings = try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)))
		change(&settings)
		return try Clips([], limits: .init(settings), rules: rules(), now: 0)
	}

	/// The rules name every kind of copy, or are refused: a name missing would show nothing in the page of the copies.
	func testRulesWithoutAKindAreRefused() throws {
		var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(Fixtures.text("clipboard.json").utf8)) as? [String: Any])
		var kinds = try XCTUnwrap(json["kinds"] as? [String: Any])
		XCTAssertNotNil(kinds.removeValue(forKey: ClipRules.Kind.mail.rawValue))
		json["kinds"] = kinds
		let broken = try JSONSerialization.data(withJSONObject: json)
		XCTAssertThrowsError(try ClipRules(json: broken)) { XCTAssertEqual("\($0)", "clipboard: no kind mail") }
	}

	private let picture = Clips.Picture(file: "a.png", type: "public.png", bytes: 1000)

	func testAPrivateCopyIsShownOnlyWhenTheUserAsksForIt() throws {
		var all = try clips()
		all.add("mot\nde passe", isSensitive: true, now: 0)
		func shown(masks: Bool) -> [Tip] { all.offers(1, hasParts: true, cleans: true, hasSensitive: true, masks: masks) }
		XCTAssertEqual(shown(masks: false).map(\.label), ["mot de passe"])
		XCTAssertEqual(shown(masks: true).map(\.label), [Clips.dots])
		XCTAssertEqual(shown(masks: true).map(\.kind), [.copied("mot\nde passe")], "the dots write the copy itself")
	}

	func testAPrivatePictureFollowsThePrivateCopies() throws {
		var all = try clips()
		all.add(picture, isSensitive: true, now: 0)
		XCTAssertEqual(all.all.map(\.isSensitive), [true])
		XCTAssertEqual(all.found("sensible").count, 1)
		var never = try clips { $0["clipSensitive"] = .number(0) }
		never.add(picture, isSensitive: true, now: 0)
		XCTAssertEqual(never.all, [])
		never.add(picture, now: 0)
		XCTAssertEqual(never.files, ["a.png"], "one that is not private is kept")
	}

	func testWhatIsForgottenOnDemandIsGone() throws {
		var all = try clips()
		all.add("secret", isSensitive: true, now: 0)
		all.pin("secret", true)
		all.add("un", now: 1)
		all.add("deux", now: 2)
		all.remove("un")
		XCTAssertEqual(all.all.map(\.text), ["deux", "secret"])
		all.clearSensitive()
		XCTAssertEqual(all.all.map(\.text), ["deux"], "a pinned one too")
	}

	/// The keyboard stays open for long: what is past its time leaves without a new copy.
	func testTimePassesWhileTheKeyboardIsOpen() throws {
		var all = try clips()
		all.add("secret", isSensitive: true, now: 0)
		all.add("un", now: 0)
		all.tidy(3599)
		XCTAssertEqual(all.all.count, 2)
		all.tidy(3600)
		XCTAssertEqual(all.all.map(\.text), ["un"])
	}

	func testAPartIsACopyThatHasNoDate() throws {
		let part = Clips.Clip(part: "06 12 34 56 78")
		XCTAssertEqual(part, Clips.Clip(text: "06 12 34 56 78", at: 0))
		XCTAssertEqual(try clips().kind(part), .phone)
	}

	/// Recognizing a very long text would slow each search.
	func testALongTextIsNotRecognized() throws {
		let rules = try rules()
		XCTAssertEqual(rules.kind("https://exemple.fr/a"), .link)
		XCTAssertEqual(rules.kind("https://exemple.fr/" + String(repeating: "a", count: 50_000)), .text)
	}

	func testALinkWithoutItsSchemeOrItsPathLosesItsTrackersToo() throws {
		let rules = try rules()
		XCTAssertEqual(rules.clean("www.exemple.fr/a?utm_source=x&id=3"), "www.exemple.fr/a?id=3")
		XCTAssertEqual(rules.clean("https://exemple.fr?utm_source=x&id=3"), "https://exemple.fr?id=3")
	}
}
