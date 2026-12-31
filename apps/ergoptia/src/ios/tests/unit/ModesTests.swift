// apps/ergoptia/src/ios/tests/unit/ModesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The modes of the keyboard and its handles, by the cases the Android keyboard replays too (ModesTest.java).
final class ModesTests: XCTestCase {
	private struct Cases: Decodable {
		struct Held: Decodable { let name: String, width, least: Double, posture: String }
		struct Chosen: Decodable { let name, posture: String, stored: [String: String], whole: Bool?, cut: Int?, mode: String }
		struct Gap: Decodable { let name: String, width, columns: Double, cut: Int, gap: Double }
		struct Small: Decodable { let width, columns: Double, small: Bool }
		struct Resize: Decodable { let name, handle: String, by, rows, room: Double, from, to: [Int] }
		struct Width: Decodable { let from, by, most: Double, to: Int }
		struct Keys: Decodable { let from, by, usual: Double, to: Int }

		let postures: [Held], modes: [Chosen], gaps: [Gap], small: [Small], resizes: [Resize], widths: [Width], keys: [Keys]
	}

	private func cases() throws -> Cases {
		let cases = try JSONDecoder().decode(Cases.self, from: Data(contentsOf: Fixtures.out.appendingPathComponent("cases/modes_vectors.json")))
		let counts = [
			cases.postures.count, cases.modes.count, cases.gaps.count, cases.small.count, cases.resizes.count, cases.widths.count, cases.keys.count
		]
		for (count, least) in zip(counts, [7, 20, 8, 4, 13, 4, 4]) { XCTAssertGreaterThanOrEqual(count, least) }
		return cases
	}

	private let phone = Screen(width: 390, height: 844)

	private func resizing(_ settings: Settings, _ screen: Screen, _ mode: Mode = .narrow) -> Resizing {
		let posture = Posture(width: screen.width, least: min(screen.width, screen.height))
		return Resizing(settings, Stand(settings, posture), mode, screen: screen)
	}

	private func room(_ screen: Screen) -> Resizing.Room { .init(rows: 5, tallest: 70, width: screen.width) }

	// ======= The shared cases =======

	func testTheScreenTellsItsPosture() throws {
		XCTAssertEqual(Posture.allCases.map(\.rawValue), ModeData.Postures.id)
		for item in try cases().postures {
			XCTAssertEqual(Posture(width: item.width, least: item.least).rawValue, item.posture, item.name)
		}
	}

	func testEachPostureHasItsMode() throws {
		XCTAssertEqual(KeyboardMode.allCases.map(\.rawValue), ModeData.Modes.id)
		for item in try cases().modes {
			var settings = try Fixtures.settings()
			for (end, mode) in item.stored { settings.write(.text(mode), to: "stand" + end) }
			// What the user never chose: a mode of another version, which a file of settings brings.
			if item.stored.values.contains("nowhere") {
				let saved = item.stored.map { "\"stand\($0.key)\": \"\($0.value)\"" }.joined(separator: ", ")
				let catalog = try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8))
				settings = try Settings(catalog, json: Data("{\"values\": {\(saved)}, \"families\": {}}".utf8))
			}
			if let isWhole = item.whole { settings["split"] = .flag(!isWhole) }
			if let cut = item.cut { settings["gapFold"] = .number(cut) }
			let posture = try XCTUnwrap(Posture(rawValue: item.posture))
			XCTAssertEqual(KeyboardMode(settings, posture).rawValue, item.mode, item.name)
		}
	}

	/// What the pages of settings show and change: the setting of the posture, and what they say of it.
	func testEachPostureHasItsSettingsAndItsHelp() throws {
		for posture in Posture.allCases {
			XCTAssertFalse(posture.help.isEmpty)
			let stand = Stand(try Fixtures.settings(), posture)
			XCTAssertEqual(stand.modeId, "stand" + posture.end)
			XCTAssertEqual(stand.placeId, "floatX" + posture.end)
			XCTAssertEqual(stand.share, 1, "only a small keyboard is lower")
		}
		XCTAssertEqual(Mode.narrow.posture(isUnfolded: true), .upright)
		for mode in [Mode.split, .whole] {
			XCTAssertEqual(mode.posture(isUnfolded: false), .lying)
			XCTAssertEqual(mode.posture(isUnfolded: true), .unfolded)
		}
		let row = try XCTUnwrap(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)).row("standWidth"))
		XCTAssertEqual(Settings.name(row, .whole, isUnfolded: true), "standWidthOpen")
	}

	/// What the fingers learned on the halves of a narrow screen is of no use on a whole keyboard.
	func testWhatTheFingersLearnedIsKeptByPlace() throws {
		var settings = try Fixtures.settings()
		for (mode, narrow, wide) in [("standard", "full", "full"), ("thumbs", "thumbs", "full"), ("right", "right", "right")] {
			settings["standFold"] = .text(mode)
			XCTAssertEqual(Stand(settings, .upright).place, narrow)
			settings["stand" + Posture.unfolded.end] = .text(mode)
			XCTAssertEqual(Stand(settings, .unfolded).place, wide)
		}
	}

	/// A wide screen shows two halves or a whole keyboard as its mode says, else as the switch of before the modes.
	func testTheScreenTellsWhichSizesItShows() throws {
		let tablet = Screen(width: 820, height: 1180)
		var settings = try Fixtures.settings()
		XCTAssertEqual(phone.mode(settings), .narrow)
		for (mode, isSplit, shown) in [("standard", true, Mode.whole), ("thumbs", false, .split), ("left", true, .split), ("left", false, .whole)] {
			settings["split"] = .flag(isSplit)
			settings["stand" + Posture.unfolded.end] = .text(mode)
			XCTAssertEqual(tablet.mode(settings), shown, "\(mode), \(isSplit)")
		}
	}

	func testHalvesPartOnlyWhereTheirKeysStayLarge() throws {
		for item in try cases().gaps {
			XCTAssertEqual(KeyboardMode.gap(cut: item.cut, width: item.width, columns: item.columns), item.gap, accuracy: 0.001, item.name)
		}
		for item in try cases().small {
			XCTAssertEqual(KeyboardMode.isSmall(width: item.width, columns: item.columns), item.small, "\(item)")
		}
	}

	func testEachHandleKeepsToTheLimits() throws {
		XCTAssertEqual(Handle.allCases.map(\.rawValue), ModeData.Handles.id)
		let settings = try Fixtures.settings()
		for item in try cases().resizes {
			let from = Sizing(height: item.from[0], width: item.from[1], hand: item.from[2], side: item.from[3], below: item.from[4])
			let to = from.dragged(try XCTUnwrap(Handle(rawValue: item.handle)), by: item.by, rows: item.rows, room: item.room, settings)
			XCTAssertEqual([to.height, to.width, to.hand, to.side, to.below], item.to, item.name)
		}
		for item in try cases().widths { XCTAssertEqual(Sizing.across(item.from, by: item.by, most: item.most), item.to, "\(item)") }
		for item in try cases().keys { XCTAssertEqual(Sizing.keys(item.from, by: item.by, usual: item.usual), item.to, "\(item)") }
	}

	// ======= Modes =======

	func testEachModeSaysItsNameItsPictureAndItsHandles() {
		for mode in KeyboardMode.allCases {
			XCTAssertFalse(mode.name.isEmpty)
			XCTAssertEqual(mode.handles.first, .top)
			for isWide in [false, true] {
				let parts = mode.parts(isWide: isWide)
				XCTAssertEqual(parts.count, mode == .thumbs ? 2 : 1)
				for part in parts {
					XCTAssertGreaterThan(part.width * part.height, 0)
					XCTAssertLessThanOrEqual(part.left + part.width, 1.001)
					XCTAssertLessThanOrEqual(part.top + part.height, 1.001)
				}
			}
		}
	}

	func testASmallKeyboardLeavesItsButtonsTheirPlace() throws {
		var settings = try Fixtures.settings()
		settings["standFold"] = .text("float")
		for (screen, place) in [390.0, 375, 320].flatMap({ screen in Stand.places.map { (screen, $0) } }) {
			settings["floatXFold"] = .number(place)
			let stand = Stand(settings, .upright)
			let panel = stand.panel(in: screen)
			let right = screen - panel.left - panel.width
			XCTAssertGreaterThanOrEqual(max(panel.left, right), Stand.target)
			XCTAssertEqual(panel.left == 0, place == 0)
			XCTAssertEqual(right == 0, place == 1000)
			XCTAssertEqual(stand.share, 0.85)
			XCTAssertEqual(stand.place, "float")
		}
		XCTAssertEqual(Stand(settings, .unfolded).panel(in: 820).width, 360, "a wide screen has more room")
		settings["floatWidthFold"] = .number(290)
		XCTAssertEqual(Stand(settings, .lying).panel(in: 844).width, 290, "until it has its own")
	}

	/// The keys of a small keyboard are lower, without a change of the settings of the usual one.
	func testTheKeysOfASmallKeyboardAreLower() throws {
		let settings = try Fixtures.settings()
		XCTAssertEqual(Sizes(settings, .narrow, screen: phone, share: 0.85).keyHeight, 54 * 0.85, accuracy: 0.001)
	}

	/// Two halves share a narrow screen when their keys stay large enough, and no key is lost.
	func testThumbsPartANarrowKeyboard() throws {
		let model = try Fixtures.model(Field(), nil)
		let whole = model.board
		XCTAssertTrue(model.parts(in: 390))
		XCTAssertFalse(model.parts(in: 280))
		XCTAssertTrue(model.parts(in: 700))
		let big = try Fixtures.model(Field(), nil) { $0.layout = "board-ergopti" }
		XCTAssertNotNil(big.bigKeys)
		XCTAssertFalse(big.parts(in: 390), "big keys have no halves on a phone")
		model.setWidth(386, centerMargin: 0)
		XCTAssertEqual(model.board.width, whole.width)
		model.setWide(false, isCut: true)
		XCTAssertEqual(model.mode, .narrow)
		XCTAssertEqual(model.board.width, whole.width + 1.5, accuracy: 0.001)
		XCTAssertEqual(Set(model.board.keys.compactMap(\.code)), Set(whole.keys.compactMap(\.code)))
		for (i, a) in model.board.keys.enumerated() {
			for b in model.board.keys.dropFirst(i + 1) {
				let isApart = a.x + a.width <= b.x + 0.001 || b.x + b.width <= a.x + 0.001 || a.y + a.height <= b.y + 0.001 || b.y + b.height <= a.y + 0.001
				XCTAssertTrue(isApart, "\(a) covers \(b)")
			}
		}
		XCTAssertFalse(model.hasSmallKeys)
		model.setWidth(264, centerMargin: 0)
		XCTAssertEqual(model.board.width, whole.width, "too narrow for two halves")
		XCTAssertTrue(model.hasSmallKeys)
		model.setWide(false)
		XCTAssertEqual(model.board.width, whole.width)
	}

	/// A mode chosen in the middle of a word leaves the word as it is.
	func testAModeChangesInsideAWord() throws {
		let field = Field()
		let model = try Fixtures.model(field, Fixtures.words()) { $0["caps"] = .flag(false) }
		model.setWidth(386, centerMargin: 0)
		model.typist.type("b")
		var choices = Settings.Choices()
		model.choose(.text("thumbs"), for: "standFold", in: &choices)
		model.setWide(false, isCut: true)
		model.typist.type("o")
		XCTAssertEqual(field.before, "bo")
		XCTAssertTrue(model.typist.isWriting)
	}

	// ======= Handles =======

	/// The names the handles say, and what a press of + does, which adds as much above as − takes away.
	func testAPressSizesAsAFingerDoes() throws {
		var resizing = resizing(try Fixtures.settings(), phone)
		for handle in Handle.allCases {
			XCTAssertFalse(handle.name.isEmpty)
			let before = resizing.value(handle)
			resizing.step(handle, isMore: false, in: room(phone))
			XCTAssertNotEqual(resizing.value(handle), before, handle.rawValue)
			resizing.step(handle, isMore: true, in: room(phone))
			XCTAssertEqual(resizing.value(handle), before, handle.rawValue)
		}
		XCTAssertEqual(resizing.value(.left), "100 %")
		XCTAssertEqual(resizing.value(.bottom), "4")
	}

	/// A wide screen has more room: the sizes of the first day of its narrower keyboards are their own.
	func testResettingOnAWideScreen() throws {
		let tablet = Screen(width: 820, height: 1180)
		var settings = try Fixtures.settings()
		for (mode, width) in [("left", ModeData.Sizes.sideWide), ("float", ModeData.Sizes.floatWide)] {
			settings["stand" + Posture.unfolded.end] = .text(mode)
			var resizing = resizing(settings, tablet, .whole)
			resizing.drag(.right, by: -50, in: room(tablet))
			XCTAssertNotEqual(resizing.value(.right), "\(width)")
			resizing.reset()
			XCTAssertEqual(resizing.value(.right), "\(width)")
		}
	}

	/// Nothing is kept until the user is done; what is tried is what is then kept.
	func testTheHandlesTryBeforeTheyKeep() throws {
		let settings = try Fixtures.settings()
		var resizing = resizing(settings, phone)
		XCTAssertTrue(resizing.changes.isEmpty)
		resizing.hold()
		resizing.drag(.top, by: 20, in: room(phone))
		resizing.drag(.top, by: 40, in: room(phone))
		XCTAssertEqual(resizing.value(.top), "62", "from where the finger came, not from the last step")
		resizing.step(.left, isMore: false, in: room(phone))
		XCTAssertEqual(resizing.changes.map(\.id), ["heightFold", "widthFold", "handFold"])
		XCTAssertEqual(resizing.tried.number("heightFold"), 62)
		XCTAssertEqual(settings.number("heightFold"), 54)
		resizing.drag(.top, by: 900, in: room(phone))
		XCTAssertEqual(resizing.value(.top), "70", "what the screen has room for")
	}

	/// The sizes of the first day are forgotten, not written: the margin follows the space between the keys again.
	func testResettingForgetsTheChoices() throws {
		var settings = try Fixtures.settings()
		settings["heightFold"] = .number(60)
		settings["sideFold"] = .number(20)
		var resizing = resizing(settings, phone)
		resizing.reset()
		for change in resizing.changes { XCTAssertNil(change.value, change.id) }
		XCTAssertEqual(resizing.changes.map(\.id), ["heightFold", "sideFold"])
		XCTAssertFalse(resizing.tried.isChosen("sideFold"))
	}

	/// A screen on its side gets sizes of its own, without those of a time when it had some, and the upright ones stay.
	func testTheHandlesSizeOneWayToHoldTheScreen() throws {
		var settings = try Fixtures.settings()
		settings["split"] = .flag(false)
		settings.write(.number(70), to: "height_flatWhole")
		settings.write(.number(130), to: "text_flat")
		let lying = Screen(width: 844, height: 390)
		var resizing = resizing(settings, lying, .whole)
		XCTAssertEqual(resizing.value(.top), "54", "apart only once asked")
		resizing.step(.bottom, isMore: true, in: room(lying))
		let tried = resizing.tried
		XCTAssertTrue(tried.flag("sizesApart"))
		let (side, upright) = (Sizes(tried, .whole, screen: lying), Sizes(tried, .whole, screen: phone))
		XCTAssertEqual([side.keyHeight, side.below, side.text], [54, 6, 1])
		XCTAssertEqual(upright.below, 4)
	}

	func testTheHandlesOfANarrowerKeyboardSizeItAlone() throws {
		var settings = try Fixtures.settings()
		settings["standFold"] = .text("left")
		var resizing = resizing(settings, phone)
		resizing.drag(.right, by: 900, in: room(phone))
		XCTAssertEqual(resizing.value(.right), "334", "the buttons beside it keep their place")
		XCTAssertEqual(resizing.changes.map(\.id), ["standWidthFold"])
		settings["standFold"] = .text("float")
		resizing = self.resizing(settings, phone)
		resizing.drag(.top, by: 27, in: room(phone))
		XCTAssertEqual(resizing.value(.top), "95 %")
		resizing.step(.right, isMore: false, in: room(phone))
		XCTAssertEqual(resizing.changes.map(\.id), ["floatWidthFold", "floatKeysFold"])
		resizing.reset()
		XCTAssertTrue(resizing.changes.isEmpty)
	}

	/// What was forgotten over the keys is forgotten for good, until the app gives the setting a value.
	func testAChoiceForgottenOverTheKeysStaysForgotten() throws {
		let catalog = try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8))
		var app = try Settings(catalog)
		app["heightFold"] = .number(60)
		var (keys, choices) = (app, Settings.Choices())
		keys.choose(nil, for: "heightFold", in: &choices)
		XCTAssertEqual(keys.number("heightFold"), 54)
		choices = try JSONDecoder().decode(Settings.Choices.self, from: JSONEncoder().encode(choices))
		func opened() throws -> Settings {
			var settings = try Settings(catalog, json: app.encoded())
			settings.follow(choices)
			return settings
		}
		XCTAssertEqual(try opened().number("heightFold"), 54)
		app["heightFold"] = .number(58)
		XCTAssertEqual(try opened().number("heightFold"), 58)
		keys.choose(.number(70), for: "heightFold", in: &choices)
		app.restore("height")
		XCTAssertEqual(try opened().number("heightFold"), 54, "put back in the app")
	}
}
