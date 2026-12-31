// apps/ergoptia/src/ios/tests/screens/keyboard/TipsBarTests.swift

import UIKit
import XCTest

@testable import KeyboardCore

/// The bar over the keys as the user has it: its buttons, the offers, and what it says in their place.
@MainActor
final class TipsBarTests: ScreenTests {
	private static let height: CGFloat = 48
	private static let words = ["bonjour", "bonsoir"].map { Tip(label: $0, kind: .word, removed: "bon") }

	private var bar: TipsBar!
	private var pressed: [KeyKind] = []
	private var taken: [String] = []

	private func open(_ change: (inout Settings) -> Void = { _ in }) throws {
		let settings = try Pages.settings(change)
		bar = TipsBar(look: Pages.look(settings), choices: BarChoices(settings))
		bar.onButton = { [weak self] in self?.pressed.append($0) }
		bar.onTip = { [weak self] in self?.taken.append($0.label) }
		show(by: { Reader(self.bar, size: CGSize(width: Reader.size.width, height: Self.height)) })
	}

	private func offer(_ tips: [Tip]) {
		bar.show(tips)
		screen.settle()
	}

	private var ids: [String] { screen.all.map(\.id) }

	func testShowsItsButtonsWhileNothingIsOffered() throws {
		try open()
		offer([])
		XCTAssertEqual(ids.first, "bar-hide", "it is asked for blindly: it never moves")
		XCTAssertTrue(ids.contains("bar-emoji") && ids.contains("bar-clips"), "\(ids)")
		XCTAssertFalse(ids.contains("bar-hands"), "a narrow screen is not cut in two")
		XCTAssertFalse(screen.names.contains(""), "VoiceOver names each button")
		try screen.tap("bar-clips")
		try screen.tap("bar-hide")
		XCTAssertEqual(pressed, [.clips, .hide])
	}

	func testAWideScreenMayBeCutInTwo() throws {
		try open()
		bar.isWide = true
		offer([])
		XCTAssertTrue(ids.contains("bar-hands"), "\(ids)")
	}

	func testShowsTheGlobeWhereIOSShowsNone() throws {
		try open()
		bar.hasGlobe = true
		offer([])
		try screen.tap("bar-globe")
		XCTAssertEqual(pressed, [.globe])
	}

	func testSaysTheLayoutInUse() throws {
		try open()
		bar.layoutName = "Ergopti"
		offer([])
		XCTAssertEqual(try screen.find("bar-layouts").value, "Ergopti")
	}

	func testATouchTakesAnOffer() throws {
		try open()
		offer(Self.words)
		XCTAssertEqual(screen.all.filter { $0.id == "tip" }.map(\.name), ["bonjour", "bonsoir"])
		XCTAssertEqual(bar.inSight.map(\.label), ["bonjour", "bonsoir"])
		try screen.tap("bonsoir")
		XCTAssertEqual(taken, ["bonsoir"])
	}

	func testTheArrowShowsTheButtonsThenTheOffers() throws {
		try open()
		offer(Self.words)
		XCTAssertEqual(try screen.find("bar-more").name, "Boutons du clavier")
		try screen.tap("bar-more")
		XCTAssertFalse(screen.has("tip"))
		XCTAssertTrue(screen.has("bar-clips"))
		XCTAssertEqual(try screen.find("bar-more").name, "Revenir aux suggestions")
		try screen.tap("bar-more")
		XCTAssertTrue(screen.has("bonjour"))
	}

	func testTheOffersHaveTheWholeBarWhileAWordIsWritten() throws {
		try open()
		bar.isWriting = true
		offer(Self.words)
		XCTAssertFalse(screen.has("bar-more"))
		XCTAssertTrue(screen.has("bar-emoji"), "the emojis stay in sight")
		XCTAssertTrue(screen.has("bar-hide"))
	}

	func testForgetsOrLearnsAnOfferOnlyOnceTheUserSaysSo() throws {
		try open()
		var said: [String] = []
		bar.answers = { tip in tip.label == "bonjour" ? [.forget("bonjour"), .keep] : tip.label == "bonsoir" ? [.learn("bonsoir"), .keep] : [] }
		bar.onAnswer = { said.append("\($1.label): \($0)") }
		offer(Self.words)
		try screen.act("Oublier", on: "bonjour")
		XCTAssertEqual(said, [], "it asks first")
		XCTAssertEqual(try screen.find("tip-forget").name, "Oublier « bonjour »")
		XCTAssertFalse(screen.has("tip-learn"))
		try screen.tap("tip-keep")
		try screen.tap("tip-forget")
		XCTAssertEqual(said, ["bonjour: keep", "bonjour: forget(\"bonjour\")"])
		offer(Self.words)
		try screen.act("Apprendre", on: "bonsoir")
		XCTAssertEqual(try screen.find("tip-learn").name, "Apprendre « bonsoir »")
		try screen.tap("tip-learn")
		XCTAssertEqual(said.last, "bonsoir: learn(\"bonsoir\")")
	}

	func testAsksNothingOfAnOfferThatHasNoAnswer() throws {
		try open()
		bar.answers = { _ in [] }
		offer(Self.words)
		XCTAssertEqual(try screen.find("bonsoir").object.accessibilityCustomActions?.count ?? 0, 0)
	}

	func testSaysSomethingInPlaceOfTheOffers() throws {
		try open()
		offer(Self.words)
		bar.say("Texte copié")
		screen.settle()
		XCTAssertTrue(screen.has("Texte copié"))
		XCTAssertFalse(screen.has("tip"))
		offer(Self.words)
		XCTAssertFalse(screen.has("Texte copié"), "the same offers come back with the next key")
		XCTAssertTrue(screen.has("bonjour"))
	}

	func testShowsTheSpeedBesideTheOffers() throws {
		try open()
		offer(Self.words)
		XCTAssertFalse(screen.has("bar-speed"))
		bar.wordsPerMinute = 62
		screen.settle()
		XCTAssertEqual(try screen.find("bar-speed").name, Texts.Keyboard.perMinute.with("count", 62))
		XCTAssertTrue(screen.has("bonjour"))
		bar.wordsPerMinute = nil
		screen.settle()
		XCTAssertFalse(screen.has("bar-speed"), "it leaves its room")
	}

	func testTheButtonThatLeavesTheTextAloneSaysWhetherItDoes() throws {
		try open()
		bar.isQuiet = false
		offer([])
		XCTAssertEqual(try screen.find("bar-quiet").value, "Désactivé")
		let plain = try colorOf("bar-quiet")
		bar.isQuiet = true
		offer([])
		XCTAssertEqual(try screen.find("bar-quiet").value, "Activé")
		XCTAssertNotEqual(try colorOf("bar-quiet"), plain, "it must not go unnoticed")
	}

	private func colorOf(_ id: String) throws -> UIColor? {
		try XCTUnwrap(try screen.find(id).object as? UIButton).configuration?.background.backgroundColor
	}

	func testUnderAPageStandWhatTheKeysNoLongerGive() throws {
		try open()
		bar.showPageButtons()
		screen.settle()
		XCTAssertEqual(ids, ["hide", "page", "emoji", "clips", "layouts", "space", "back"].map { "bar-\($0)" })
		try screen.tap("bar-back")
		XCTAssertEqual(pressed, [.back])
	}

	/// The light of the writing with one button, seen on the edge of the offer it is on.
	func testTheLightRingsOneOffer() throws {
		try open()
		offer(Self.words)
		let offers = screen.views(OfferView.self)
		let before = try offers.map(edge)
		bar.light { $0 == 1 }
		screen.settle()
		let lit = try offers.map(edge)
		XCTAssertEqual(lit[0], before[0])
		XCTAssertNotEqual(lit[1], before[1])
		bar.light { _ in false }
		screen.settle()
		XCTAssertEqual(try offers.map(edge), before)
	}

	/// The color at the middle of the top edge.
	private func edge(_ offer: OfferView) throws -> [UInt8] {
		let format = UIGraphicsImageRendererFormat()
		(format.scale, format.preferredRange) = (1, .standard)
		let picture = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1), format: format).image { context in
			context.cgContext.translateBy(x: -(offer.bounds.midX / 2).rounded(), y: -1)
			offer.draw(offer.bounds)
		}
		let data = try XCTUnwrap(picture.cgImage?.dataProvider?.data) as Data
		return Array(data.prefix(4))
	}

	func testRecallsTheAbbreviationOfAHotstring() throws {
		try open { $0["tipInput"] = .flag(true) }
		let tip = Tip(label: "adresse", kind: .hotstring(left: "★"), removed: "adr")
		offer([tip])
		let recalling = try XCTUnwrap(screen.views(OfferView.self).first).width(Self.height)
		try open()
		offer([tip])
		let plain = try XCTUnwrap(screen.views(OfferView.self).first).width(Self.height)
		XCTAssertNotEqual(recalling, plain, "« adr★ → » is written before the word, in place of the key")
		XCTAssertEqual(try screen.find("tip").name, "adresse", "VoiceOver says what is written")
	}

	/// A finger just past Enter means Enter: that edge of the button that hides belongs to the keys.
	func testTheEdgeOverTheKeysIsLent() throws {
		try open()
		offer([])
		let low = CGPoint(x: 10, y: Self.height - 1)
		XCTAssertFalse(bar.point(inside: low, with: nil))
		XCTAssertTrue(bar.point(inside: CGPoint(x: 10, y: Self.height / 2), with: nil))
		XCTAssertTrue(bar.point(inside: CGPoint(x: Reader.size.width / 2, y: Self.height - 1), with: nil))
		bar.isBesideKeys = false
		XCTAssertTrue(bar.point(inside: low, with: nil), "a page has no key there")
	}
}
