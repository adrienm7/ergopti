// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/KeyTranslationTests.swift

// ==============================================================================
// MODULE: Key Translation Tests
// DESCRIPTION:
// What the launcher concludes from the characters a layout gives for one key: a
// dead key is never a direct character, a refused or broken answer is no answer,
// and a layout that changes meanwhile proves nothing.
// ==============================================================================

import Carbon
import Foundation
import XCTest
@testable import ErgoptiPlus

final class KeyTranslationTests: XCTestCase {
	private let source = "a.layout", codes: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25, 29]
	private var asked: [[UInt32]] = []
	/// The keys that do not simply write their own number.
	private var special: [UInt16: KeyboardKeyTranslation] = [:]

	private func written(_ text: String, room: Int = 256, dead: UInt32 = 0) -> KeyboardKeyTranslation {
		let units = Array(text.utf16)
		return KeyboardKeyTranslation(units: units + [UniChar](repeating: 7, count: max(0, room - units.count)), length: units.count, deadState: dead)
	}
	private func translate(_ layout: UnsafePointer<UCKeyboardLayout>, _ code: UInt16, _ modifiers: UInt32, _ type: UInt32) -> KeyboardKeyTranslation {
		asked.append([UInt32(code), modifiers, type])
		return special[code] ?? written("\(code)/\(modifiers)")
	}
	private func data(_ size: Int = MemoryLayout<UCKeyboardLayout>.size, fill: UInt8 = 0) -> CFData { Data(repeating: fill, count: size) as CFData }

	func testAnAnswerIsReadOnlyWhenItIsWhole() {
		XCTAssertEqual(written("é").text, .text("é"))
		XCTAssertEqual(written("").text, .text(""))
		XCTAssertEqual(written("😀").text, .text("😀"))
		var other = written("é")
		other.status = -50
		XCTAssertEqual(other.text, .refused)
		for (length, text) in [(-1, KeyboardKeyTranslation.Text.refused), (2, .text("ab")), (3, .refused)] {
			XCTAssertEqual(KeyboardKeyTranslation(units: Array("ab".utf16), length: length).text, text, "\(length)")
		}
		XCTAssertEqual(KeyboardKeyTranslation(units: [0xd83d], length: 1).text, .malformed, "half a character")
	}

	// ==========================
	// ===== One key alone =====
	// ==========================

	private func probe(_ codes: [UInt16], data: CFData?, name: String = "a.layout", after: String = "a.layout") throws -> KeyboardSourceProbeReceipt {
		try probeSelectedKeyboardSource(.init(sourceID: source, codes: codes), readSnapshot: { KeyboardSourceSnapshot(sourceID: name, data: data, keyboardType: 40) },
			readCurrentID: { after }, translate: translate)
	}

	func testOnlyAPrintedCharacterIsDirect() throws {
		special = [1: written("^", dead: 3), 2: written(""), 3: written("", dead: 1), 4: written("ù")]
		let receipt = try probe([1, 2, 3, 4], data: data())
		XCTAssertEqual(receipt, KeyboardSourceProbeReceipt(version: 1, sourceID: source, keyboardType: 40, levels: [
			.init(code: 1, text: "^", dead: true, direct: false), .init(code: 2, text: "", dead: false, direct: false),
			.init(code: 3, text: "", dead: true, direct: false), .init(code: 4, text: "ù", dead: false, direct: true),
		]))
		XCTAssertEqual(asked, [[1, 0, 40], [2, 0, 40], [3, 0, 40], [4, 0, 40]])
	}

	func testAChangedOrBrokenLayoutProvesNothing() throws {
		func cause(_ body: () throws -> Void) -> KeyboardSourceProbeError? { do { try body(); return nil } catch { return error as? KeyboardSourceProbeError } }
		XCTAssertEqual(cause { _ = try probe([1], data: data(), name: "other") }, .sourceChanged)
		XCTAssertEqual(cause { _ = try probe([1], data: data(), after: "other") }, .sourceChanged)
		XCTAssertEqual(cause { _ = try probe([1], data: nil) }, .unavailableLayout)
		XCTAssertEqual(cause { _ = try probe([1], data: data(MemoryLayout<UCKeyboardLayout>.size - 1)) }, .unavailableLayout)
		special = [1: KeyboardKeyTranslation(units: [0xd83d], length: 1), 2: KeyboardKeyTranslation(status: -50, units: [], length: 0)]
		XCTAssertEqual(cause { _ = try probe([1], data: data()) }, .invalidUnicode)
		XCTAssertEqual(cause { _ = try probe([2], data: data()) }, .translationFailed)
	}

	func testTheRequestForKeysIsExact() {
		func parse(_ words: [String]) -> KeyboardSourceProbeInvocation? { .parse(arguments: ["launcher"] + words) }
		let most = (0..<128).map(String.init)
		XCTAssertEqual(parse(["--keyboard-source-probe", "a", "0"])?.codes, [0])
		XCTAssertEqual(parse(["--keyboard-source-probe", "a"] + most)?.codes.count, 128)
		XCTAssertNotNil(parse(["--keyboard-source-probe", String(repeating: "a", count: 1024), "0"]))
		for words in [["--other", "a", "0"], ["--keyboard-source-probe", "", "0"], ["--keyboard-source-probe", String(repeating: "a", count: 1025), "0"],
					  ["--keyboard-source-probe", "a\0b", "0"], ["--keyboard-source-probe", "a"] + most + ["0"]] {
			XCTAssertNil(parse(words), "\(words.prefix(2))")
		}
		typealias Worker = KeyboardSourceProbeWorker
		XCTAssertTrue(Worker.handles(arguments: ["launcher", "--keyboard-source-probe"]))
		XCTAssertFalse(Worker.handles(arguments: ["launcher"])); XCTAssertFalse(Worker.handles(arguments: []))
		XCTAssertEqual(Worker.run(arguments: ["launcher", "--keyboard-source-probe"], probe: { _ in throw KeyboardSourceProbeError.sourceChanged }), 64)
		let wrong = KeyboardSourceProbeReceipt(version: 1, sourceID: "a", keyboardType: 40, levels: [.init(code: 2, text: "x", dead: false, direct: true)])
		XCTAssertEqual(Worker.run(arguments: ["launcher", "--keyboard-source-probe", "a", "1"], probe: { _ in wrong }, writeOutput: { _ in true }), 70, "the answer for another key")
	}

	func testTheAnswerKeepsItsFieldNames() throws {
		let receipt = KeyboardSourceProbeReceipt(version: 1, sourceID: "a", keyboardType: 40, levels: [.init(code: 2, text: "x", dead: false, direct: true)])
		let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(receipt)) as? NSDictionary)
		XCTAssertEqual(fields, ["version": 1, "source_id": "a", "keyboard_type": 40, "levels": [["code": 2, "text": "x", "dead": false, "direct": true] as [String: Any]]] as NSDictionary)
	}

	// ==============================
	// ===== The row of digits =====
	// ==============================

	private var request: NumberRowSourceProbeInvocation { .init(sourceID: source, codes: codes) }
	private func snapshot(_ data: CFData?, name: String = "a.layout", type: UInt32 = 40) -> KeyboardSourceSnapshot { .init(sourceID: name, data: data, keyboardType: type) }
	/// The answer for the row, in its order: nothing, Shift, Caps, both.
	private func whole(_ text: String = "x") -> NumberRowSourceProbeReceipt {
		let states = [(false, false), (false, true), (true, false), (true, true)]
		return .init(version: 1, sourceID: source, keyboardType: 40,
			levels: states.flatMap { state in codes.map { .init(code: $0, caps: state.0, shift: state.1, text: text, deadState: 9) } })
	}

	func testTheRowKeepsItsFieldNames() throws {
		let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(whole())) as? [String: Any])
		XCTAssertEqual(Set(fields.keys), ["version", "source_id", "keyboard_type", "levels"])
		XCTAssertEqual(Set(try XCTUnwrap(fields["levels"] as? [[String: Any]])[0].keys), ["code", "caps", "shift", "text", "dead_state"])
	}

	func testTheRowIsReadFromACopyOfTheLayout() throws {
		let original = data(MemoryLayout<UCKeyboardLayout>.size + 10, fill: 5)
		try withFrozenNumberRowLayout(original) { layout, bytes in
			XCTAssertEqual(bytes, Data(repeating: 5, count: MemoryLayout<UCKeyboardLayout>.size + 10))
			XCTAssertEqual(Data(bytes: UnsafeRawPointer(layout), count: bytes.count), bytes)
			XCTAssertNotEqual(UnsafeRawPointer(layout), UnsafeRawPointer(try XCTUnwrap(CFDataGetBytePtr(original))))
		}
	}

	func testARowOfAnotherLayoutIsNotRead() {
		func cause(_ request: NumberRowSourceProbeInvocation, _ snapshot: KeyboardSourceSnapshot) -> NumberRowSourceProbeError? {
			do { _ = try probeSelectedNumberRowSource(request, readSnapshot: { snapshot }); return nil } catch { return error as? NumberRowSourceProbeError }
		}
		XCTAssertEqual(cause(request, snapshot(data(), name: "other")), .sourceChanged)
		XCTAssertEqual(cause(request, snapshot(nil)), .unavailableLayout)
		XCTAssertEqual(cause(request, snapshot(data(MemoryLayout<UCKeyboardLayout>.size - 1))), .unavailableLayout)
		XCTAssertEqual(cause(.init(sourceID: "", codes: codes), snapshot(data(), name: "")), .invalidArguments)
	}

	func testTheRequestForTheRowIsExact() {
		let ten = codes.map(String.init), flag = "--number-row-source-probe"
		func parse(_ words: [String]) -> NumberRowSourceProbeInvocation? { .parse(arguments: ["launcher"] + words) }
		XCTAssertEqual(parse([flag, "a"] + ten)?.codes, codes)
		XCTAssertNotNil(parse([flag, String(repeating: "a", count: 1024)] + ten))
		XCTAssertNotNil(parse([flag, "a"] + ten.dropLast() + ["127"]))
		let nine = Array(ten.dropLast()), long = String(repeating: "a", count: 1025)
		var wrong: [[String]] = [["--other", "a"] + ten, [flag, "a"] + nine, [flag]]
		wrong += ["", "a\0", long].map { [flag, $0] + ten }
		wrong += [["29", "1"], ["128"], ["18"]].map { [flag, "a"] + nine + $0 }
		for words in wrong {
			XCTAssertNil(parse(words), "\(words.count)")
		}
		typealias Worker = NumberRowSourceProbeWorker
		XCTAssertTrue(Worker.handles(arguments: ["launcher", flag]))
		XCTAssertFalse(Worker.handles(arguments: ["launcher"])); XCTAssertFalse(Worker.handles(arguments: []))
		XCTAssertEqual(Worker.run(arguments: ["launcher", flag], probe: { _ in throw NumberRowSourceProbeError.sourceChanged }), 64)
	}

	func testAnAnswerForAnotherRowIsRefused() {
		let good = whole(), most = String(repeating: "a", count: 1024)
		func changed(_ index: Int, _ change: (NumberRowSourceProbeLevel) -> NumberRowSourceProbeLevel) -> NumberRowSourceProbeReceipt {
			var levels = good.levels
			levels[index] = change(levels[index])
			return .init(version: 1, sourceID: source, keyboardType: 40, levels: levels)
		}
				func other(code: UInt16? = nil, caps: Bool? = nil, shift: Bool? = nil, text: String = "") -> NumberRowSourceProbeReceipt {
			changed(5) { .init(code: code ?? $0.code, caps: caps ?? $0.caps, shift: shift ?? $0.shift, text: text, deadState: 0) }
		}
		XCTAssertTrue(good.matches(request)); XCTAssertTrue(other(text: most).matches(request))
		for wrong in [other(code: 1), other(caps: true), other(shift: true), other(text: most + "a"), other(text: "\0")] {
			XCTAssertFalse(wrong.matches(request))
		}
		XCTAssertFalse(good.matches(.init(sourceID: "other", codes: codes)))
		XCTAssertFalse(NumberRowSourceProbeReceipt(version: 1, sourceID: "", keyboardType: 40, levels: good.levels).matches(.init(sourceID: "", codes: codes)), "a request that is not valid")
	}
}
