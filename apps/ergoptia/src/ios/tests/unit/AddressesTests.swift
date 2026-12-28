// apps/ergoptia/src/ios/tests/unit/AddressesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

final class AddressesTests: XCTestCase {
	private struct Stories: Decodable {
		struct Limits: Decodable { let most_addresses: Int }
		struct Story: Decodable {
			struct Step: Decodable {
				let `do`, ask, value: String?
				let answer: [String]?
			}
			let name: String
			let steps: [Step]
		}
		let most: Int
		let domains: [String]
		let limits: Limits
		let stories: [Story]
	}

	private func addresses(_ all: [String] = []) throws -> Addresses {
		try Addresses(all, rules: .init(json: Data(Fixtures.text("mail.json").utf8)))
	}

	/// The steps about addresses of the stories every system replays (learned_vectors.json).
	func testTheSharedStories() throws {
		let file = try JSONDecoder().decode(Stories.self, from: Fixtures.learnedCases())
		var asked = 0
		for story in file.stories {
			let rules = Addresses.Rules(most: file.limits.most_addresses, shortest: 1, domains: file.domains)
			var addresses = Addresses([], rules: rules)
			for step in story.steps {
				let value = step.value ?? ""
				let found: [String]
				switch (step.do, step.ask) {
				case ("address", _):
					addresses.learn(value)
					continue
				case ("forget_address", _):
					addresses.forget(value)
					continue
				case (_, "is_address"): found = ["\(Addresses.isAddress(value))"]
				case (_, "list_addresses"): found = addresses.all
				case (_, "addresses"): found = addresses.starting(value, isField: true, max: file.most)
				default: continue
				}
				asked += 1
				XCTAssertEqual(found, step.answer, "\(story.name): \(value)")
			}
		}
		XCTAssertGreaterThan(asked, 20)
	}

	/// The typist does not hold its field: the test does.
	private var held: Field?

	private func typing(_ change: (inout Settings) -> Void = { _ in }) throws -> (KeyboardModel, Field) {
		let field = Field()
		held = field
		let model = try Fixtures.model(field, Fixtures.words(), change)
		model.typist.addresses = try addresses(["jean.dupont@exemple.fr"])
		return (model, field)
	}

	private func write(_ text: String, _ model: KeyboardModel) { for sign in text { model.typist.type(String(sign)) } }

	func testAnAddressInATextLosesItsCapitalAndIsRemembered() throws {
		let (model, field) = try typing()
		write("Paul@exemple.fr ", model)
		XCTAssertEqual(field.before, "paul@exemple.fr ")
		XCTAssertEqual(model.typist.addresses?.all, ["paul@exemple.fr", "jean.dupont@exemple.fr"])
		write("bjr★", model)
		XCTAssertTrue(field.before.hasPrefix("paul@exemple.fr bonjour"), "the text goes on as another: \(field.before)")
	}

	func testNothingIsCorrectedNorReplacedInsideAnAddress() throws {
		let (model, field) = try typing()
		write("etait@bjr", model)
		XCTAssertEqual(field.before, "etait@bjr")
		write(".fr,", model)
		XCTAssertEqual(field.before, "etait@bjr.fr,")
	}

	func testAFieldOfAddressesOffersThoseTyped() throws {
		let (model, field) = try typing()
		model.start(.mail)
		write("j", model)
		let offer = try XCTUnwrap(model.typist.tips().first)
		XCTAssertEqual(offer.label, "jean.dupont@exemple.fr")
		model.take(offer)
		XCTAssertEqual(field.before, "jean.dupont@exemple.fr", "no space after it")
		field.before = ""
		write("Anne@g", model)
		XCTAssertEqual(model.typist.tips().map(\.label), ["anne@gmail.com"])
	}

	/// An address that no space ends is remembered when its field is left.
	func testTheLastAddressOfAFieldIsRemembered() throws {
		let (model, _) = try typing()
		model.start(.mail)
		write("anne@exemple.fr", model)
		XCTAssertEqual(model.typist.addresses?.all.count, 1)
		model.typist.leave()
		XCTAssertEqual(model.typist.addresses?.all.first, "anne@exemple.fr")
	}

	func testBothSwitchesAreObeyed() throws {
		var (model, field) = try typing { $0["mailLearn"] = .flag(false) }
		write("anne@exemple.fr ", model)
		XCTAssertEqual(model.typist.addresses?.all.count, 1)
		(model, field) = try typing { $0["mail"] = .flag(false) }
		write("Paul@exemple.fr", model)
		XCTAssertEqual(field.before, "Paul@exemple.fr")
		XCTAssertEqual(model.typist.tips().filter { $0.kind == .address }, [])
	}

	/// The words come first in a text: an address waits behind them.
	func testATextOffersOneAddressAfterItsWords() throws {
		let (model, _) = try typing()
		write("je", model)
		let tips = model.typist.tips()
		XCTAssertEqual(tips.filter { $0.kind == .address }.map(\.label), ["jean.dupont@exemple.fr"])
		XCTAssertNotEqual(tips.first?.kind, .address)
	}

	/// A word sent away is offered no more, nor written by a correction, and stays so in the file; keeping it brings it back.
	func testAWordSentAwayIsNeverOfferedAgain() throws {
		let words = try Fixtures.words()
		let offered = words.suggest("bonj", max: 3)
		let word = try XCTUnwrap(offered.first)
		words.ban(word)
		XCTAssertFalse(words.suggest("bonj", max: 3).contains(word))
		let again = try Fixtures.words(learned: words.learned)
		XCTAssertFalse(again.suggest("bonj", max: 3).contains(word))
		again.keep(word)
		XCTAssertTrue(again.suggest("bonj", max: 3).contains(word))
	}

	func testALowBatteryGuessesNoWord() throws {
		let (model, field) = try typing()
		model.typist.options.guesses = false
		write("bonj", model)
		XCTAssertFalse(model.typist.tips().contains { $0.kind == .word })
		XCTAssertTrue(model.typist.nextLetters().isEmpty)
		field.before = ""
		write("bjr★", model)
		XCTAssertEqual(field.before, "bonjour ", "the hotstrings stay")
		XCTAssertTrue(Battery.isLow(level: 0.15, isPlugged: false))
		for (level, isPlugged) in [(Float(0.16), false), (0.1, true), (-1, false)] {
			XCTAssertFalse(Battery.isLow(level: level, isPlugged: isPlugged))
		}
	}
}
