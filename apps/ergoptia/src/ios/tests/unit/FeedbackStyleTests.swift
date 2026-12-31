// apps/ergoptia/src/ios/tests/unit/FeedbackStyleTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

final class FeedbackStyleTests: XCTestCase {
	private func catalog() throws -> FeedbackCatalog { try FeedbackCatalog(json: Data(Fixtures.text("feedback.json").utf8)) }
	private func settings() throws -> Settings { try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8))) }

	/// Every ready-made style is worn whole: each setting it says is one of iOS, or one that iOS keeps for itself.
	func testEveryStyleIsWorn() throws {
		let (catalog, usual) = (try catalog(), try settings())
		XCTAssertGreaterThan(catalog.styles.count, 15)
		for style in catalog.styles {
			var settings = usual
			settings["soundVolume"] = .number(95)
			FeedbackStyle(style).wear(&settings, catalog)
			let made = FeedbackSettings(settings, canVibrate: true, hasOwnSound: false)
			var answers = FeedbackAnswers(catalog)
			for event in catalog.events { _ = answers.give(event.id, now: 0, made) }
			XCTAssertEqual(style.set.contains("sound=true"), made.sounds, style.id)
			if !style.set.contains(where: { $0.hasPrefix("soundVolume") }) {
				XCTAssertEqual(settings["soundVolume"], usual["soundVolume"], "what the style does not say is as at first")
			}
		}
	}

	/// A style goes to another phone with its vibrations, which take a free name there.
	func testAStyleTravels() throws {
		let catalog = try catalog()
		var (mine, theirs) = (try settings(), try settings())
		let id = try XCTUnwrap(FeedbackStyle.keep(Rhythm("20,30,90;20,0,90|Deux", limits: catalog.limits), as: nil, &mine, catalog))
		mine.choose(felt: true, "enter", id)
		mine.choose(felt: false, "group_words", "bell")
		FeedbackStyle.keep(Rhythm("50,0,50|Un", limits: catalog.limits), as: nil, &theirs, catalog)
		let file = try FeedbackStyle(now: mine, catalog).file(catalog)
		try FeedbackStyle(file: file, theirs, catalog).wear(&theirs, catalog)
		XCTAssertEqual(FeedbackStyle.own(theirs), ["own_1": "50,0,50|Un", "own_2": "20,30,90;20,0,90|Deux"])
		XCTAssertEqual(theirs.choice(felt: true, "enter"), "own_2")
		XCTAssertEqual(theirs.choice(felt: false, "group_words"), "bell")
		XCTAssertEqual(theirs.choice(felt: false, "enter"), FeedbackChoices.group)
	}

	/// A sound is found by its name or its family, whatever the accents, and among those the user marked.
	func testASoundIsFound() throws {
		let catalog = try catalog()
		var (settings, asked) = (try settings(), FeedbackCatalog.Asked(isForKeys: true))
		let all = catalog.shelves(asked, settings).flatMap(\.sounds)
		XCTAssertGreaterThan(all.count, 60)
		asked.text = "MARIMB"
		XCTAssertEqual(catalog.shelves(asked, settings).flatMap(\.sounds).map(\.id), ["marimba"])
		asked.text = try XCTUnwrap(catalog.families.first).name.uppercased()
		XCTAssertGreaterThan(catalog.shelves(asked, settings).flatMap(\.sounds).count, 1)
		(asked.text, asked.isFavorite) = ("", true)
		XCTAssertTrue(catalog.shelves(asked, settings).isEmpty)
		FeedbackCatalog.like("piano", &settings)
		FeedbackCatalog.like("marimba", &settings)
		FeedbackCatalog.like("piano", &settings)
		XCTAssertEqual(catalog.shelves(asked, settings).flatMap(\.sounds).map(\.id), ["marimba"])
		asked = .init(isForKeys: false)
		XCTAssertGreaterThan(catalog.shelves(asked, settings).flatMap(\.sounds).count, all.count)
	}

	/// The first choice of each list is what stands until the user chooses.
	func testTheFirstChoiceIsTheUsualOne() throws {
		let settings = try settings()
		for id in [FeedbackChoices.all, "group_words", "letter"] {
			XCTAssertEqual(FeedbackCatalog.plain(id).first, settings.choice(felt: true, id))
			XCTAssertEqual(Set(FeedbackCatalog.plain(id)).count, FeedbackCatalog.plain(id).count)
		}
	}

	func testAnotherFileIsRefusedWhole() throws {
		let (catalog, settings) = (try catalog(), try settings())
		func refusal(_ text: String) -> FeedbackStyle.Refusal? {
			do {
				_ = try FeedbackStyle(file: Data(text.utf8), settings, catalog)
				return nil
			} catch { return error as? FeedbackStyle.Refusal }
		}
		func file(_ settings: String = "", _ patterns: String = "", kind: String = "keyboard-style", format: Int = 1) -> String {
			"{\"kind\":\"\(kind)\",\"format\":\(format),\"settings\":{\(settings)},\"patterns\":{\(patterns)}}"
		}
		XCTAssertNil(refusal(file()))
		XCTAssertNil(refusal(file("\"vibrateKind\":\"own\"")), "one of Android alone is left out")
		for wrong in [
			"", "{}", file(kind: "theme"), file(format: 2), file("\"layout\":\"azerty\""), file("\"soundVolume\":900"),
			file("\"sound\":\"yes\""), file("\"sound_events\":\"[]\""), file("", "\"own_1\":\"9999,0,50|Long\"")
		] {
			XCTAssertEqual(refusal(wrong), .wrong, wrong)
		}
		let many = (0...catalog.limits.patterns).map { "\"own_\($0)\":\"\($0 + 10),0,50|N\"" }.joined(separator: ",")
		XCTAssertEqual(refusal(file("", many)), .tooMany)
	}
}
