// apps/ergoptia/src/ios/tests/unit/SmallRulesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The ends of the small rules: sums, widths, names, addresses, sizes and settings.
final class SmallRulesTests: XCTestCase {
	private func settings(_ change: (inout Settings) -> Void = { _ in }) throws -> Settings {
		var settings = try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)))
		change(&settings)
		return settings
	}

	/// The three offers always seen: those that fit exactly keep their width.
	func testTheWidthsOfTheOffers() {
		XCTAssertNil(TipWidths.most([10, 20, 30, 500], room: 60))
		XCTAssertEqual(TipWidths.most([10, 20, 90], room: 60), 30)
		XCTAssertEqual(TipWidths.most([50, 50, 50], room: 60), 20)
		XCTAssertNil(TipWidths.most([], room: 0))
		XCTAssertEqual(TipWidths.all([100, 90, 300, 40], width: 320, gap: 10, fills: true), [100, 90, 110, 40])
		XCTAssertEqual(TipWidths.all([60, 70, 270, 120], width: 230, gap: 10, fills: true), [60, 70, 80, 120])
	}

	func testANameWrittenMostOftenComesFirst() {
		let names = Names(["Zoé Martin", "zoe durand", "Zoé Blanc", "Élan Vert", "ÉLAN Bleu"])
		XCTAssertEqual(names.suggest("zo").first, "Zoé")
		XCTAssertEqual(names.suggest("éla"), ["ÉLAN", "Élan"], "as often: always the same one")
	}

	func testAnAddressIsLearnedOnceAndOfferedInItsPlace() {
		var addresses = Addresses([], rules: .init(most: 2, shortest: 3, domains: ["free.fr"]))
		XCTAssertFalse(addresses.learn("pas une adresse"))
		XCTAssertTrue(addresses.learn("ada@a.fr"))
		XCTAssertFalse(addresses.learn("ada@a.fr"), "it is the last one already")
		XCTAssertTrue(addresses.learn("bob@b.fr"))
		XCTAssertTrue(addresses.learn("cid@c.fr"))
		XCTAssertEqual(addresses.all, ["cid@c.fr", "bob@b.fr"])
		XCTAssertEqual(addresses.starting("ci", isField: false, max: 5), [], "too short for a text")
		XCTAssertEqual(addresses.starting("ci", isField: true, max: 5), ["cid@c.fr"])
		XCTAssertEqual(addresses.starting("cid", isField: false, max: 5), ["cid@c.fr"])
	}

	/// One hand: the keyboard stands at its side, never over the buttons beside it.
	func testAKeyboardForOneHandStandsAtItsSide() throws {
		func panel(_ side: String, _ screen: Double) throws -> (left: Double, width: Double) {
			let posture = Posture.upright
			return Stand(try settings { $0[KeyboardMode.setting + posture.end] = .text(side) }, posture).panel(in: screen)
		}
		XCTAssertEqual(try panel("full", 400).width, 400)
		let (left, right) = (try panel("left", 400), try panel("right", 400))
		XCTAssertEqual(left.left, 0)
		XCTAssertEqual(right.left + right.width, 400)
		XCTAssertEqual(left.width, right.width)
		XCTAssertEqual(try panel("left", 100).width, 100 - Stand.beside)
		XCTAssertEqual(try panel("left", 10).width, 0)
	}

	/// Every place of the catalogue is one the keyboard knows.
	func testTheKeysStandAtTheSideChosen() throws {
		for mode in [Mode.narrow, .split] {
			for place in ["center", "left", "right"] {
				let sizes = Sizes(try settings { $0["padPlace"] = .text(place) }, mode, isLying: false)
				let (left, width) = sizes.keys(in: 1000, isPad: true)
				XCTAssertTrue(left >= 0 && left + width <= 1000)
				if mode == .split { XCTAssertEqual(left + width / 2 < 499, place == "left", place) }
			}
		}
	}

	func testATextWithoutLettersHasNoCapital() {
		XCTAssertEqual(Casing.title(""), "")
		XCTAssertEqual(Casing.title("élan"), "Élan")
	}

	func testSignsThatAreNoPairAreRefused() {
		let json = #"{"groups":[{"name":"g","pairs":[["(",")"],["*"]]}]}"#
		XCTAssertThrowsError(try Wraps(json: Data(json.utf8))) { XCTAssertTrue("\($0)".contains("is no pair"), "\($0)") }
	}

	/// The name of the text before, whatever stands between: nothing but a sum is worked out.
	func testWhatIsNoSumGivesNothing() {
		for text in ["1/0=", "0/0=", "3+=", "3*=", "(1+2=", "2+(=", "1.2.3+1=", "x2+1=", "1,5+1.5=", "=", "12="] {
			XCTAssertNil(Sum.result(of: text, separator: ","), text)
		}
		let long = String(repeating: "9", count: 38)
		XCTAssertNil(Sum.result(of: Array(repeating: long, count: 5).joined(separator: "*") + "=", separator: ","), "too large for a number")
		XCTAssertEqual(Sum.result(of: "3+4*2=", separator: ","), "11")
		XCTAssertEqual(Sum.result(of: "-(1-3)/4=", separator: ","), "0,5")
	}

	/// A word is spelled when its letters come slowly; too few of them, or some that no finger typed, tell nothing.
	func testHowAWordIsSpelled() throws {
		let rules = try Fixtures.rules()
		XCTAssertTrue(rules.isSpelled([0, 1, 2], letters: 3))
		XCTAssertFalse(rules.isSpelled([0, 0.2, 0.4], letters: 3))
		XCTAssertFalse(rules.isSpelled([0, 5], letters: 2))
		XCTAssertFalse(rules.isSpelled([0, 5, 10], letters: 4))
	}

	/// What closes says nothing by itself: a text that holds only such signs ends no sentence.
	func testASentenceStartsAfterItsPeriodAlone() {
		XCTAssertTrue(KeyboardModel.startsSentence("(Oui.) "))
		XCTAssertFalse(KeyboardModel.startsSentence("(Oui) "))
		XCTAssertFalse(KeyboardModel.startsSentence("\") "))
	}

	/// Guillemets around nothing leave nothing.
	func testEmptyGuillemetsAreTakenAway() throws {
		for text in ["«»", "« »", "«\u{00A0}\u{00A0}»"] {
			let changes = Selection.changes(text, try Fixtures.rules().selection)
			XCTAssertEqual(changes.first?.label, "Sans « »", text)
			XCTAssertEqual(changes.first?.text, "", text)
		}
	}
}
