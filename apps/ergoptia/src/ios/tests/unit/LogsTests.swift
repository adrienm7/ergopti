// apps/ergoptia/src/ios/tests/unit/LogsTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The logs of the keyboard: the lines and the files are those of Android, held to the same cases (log_vectors.json).
final class LogsTests: XCTestCase {
	private typealias Object = [String: Any]

	private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
	private let field = Field()
	private var lines: [LogLine] = []

	override func tearDownWithError() throws {
		if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
	}

	private func object(_ file: URL) throws -> Object {
		try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? Object)
	}

	private func cases(_ part: String, _ kind: String? = nil) throws -> [Object] {
		let all = try object(Fixtures.out.appendingPathComponent("cases/log_vectors.json"))
		let found = kind.map { (all[part] as? Object)?[$0] } ?? (all[part] as? Object)?["cases"]
		let cases = try XCTUnwrap(found as? [Object])
		XCTAssertFalse(cases.isEmpty)
		return cases
	}

	private func object(_ line: LogLine) throws -> Object {
		try XCTUnwrap(JSONSerialization.jsonObject(with: Data(line.written.utf8)) as? Object)
	}

	/// The lines of a kind the keyboard told.
	private func told(_ kind: String) throws -> [Object] { try lines.map(object).filter { $0["k"] as? String == kind } }

	/// Without what says its kind, which the cases leave out.
	private func same(_ line: LogLine, _ expected: Object, _ id: String) throws {
		var said = try object(line)
		said["k"] = nil
		XCTAssertEqual(NSDictionary(dictionary: said), NSDictionary(dictionary: expected), id)
	}

	func testFieldsThatKeep() throws {
		for one in try cases("fields") {
			func flag(_ name: String) throws -> Bool { try XCTUnwrap(one[name] as? Bool, name) }
			let kept = Trace.takes(
				learns: try flag("learns"), isSecret: try flag("secret"), isPlain: try flag("plain"), isNumbers: try flag("numbers"), isOurs: try flag("ours"))
			XCTAssertEqual(kept, try flag("kept"), "\(one["id"]!)")
		}
	}

	func testWordOfEachCharacter() throws {
		for one in try cases("words") {
			var words = WordIds()
			for (at, step) in try XCTUnwrap(one["steps"] as? [[Any]]).enumerated() {
				let kind = step[0] as! String
				if kind == "forget" {
					words.forget()
					continue
				}
				let found = kind == "erase" ? words.erase() : words.write((step[1] as! NSNumber).intValue, step[2] as! String)
				XCTAssertEqual(found, (step.last as! NSNumber).intValue, "\(one["id"]!), step \(at)")
			}
		}
		var words = WordIds()
		for _ in 0..<Tuning.Logs.wordChars { _ = words.write(0, "a ") }
		for _ in 0..<Tuning.Logs.wordChars { XCTAssertGreaterThan(words.erase(), 1) }
		XCTAssertEqual(words.erase(), 0, "too far from the cursor")
	}

	/// What is typed again in the place of a letter tells that it is the same word.
	func testALetterTypedAgain() throws {
		let model = try model()
		for letter in "ab" { model.typist.type(String(letter)) }
		model.typist.back()
		model.typist.type("c")
		XCTAssertEqual(try (told("write") + told("erase")).map { $0["word"] as? Int }, [1, 1, 1, 1])
		let session = try XCTUnwrap(told("session").first)
		XCTAssertEqual("\(session["field"]!) \(session["enter"]!)", "text line")
	}

	func testFilesThatTurn() throws {
		func parts(_ one: Object) throws -> [LogFiles.Part] {
			try XCTUnwrap(one["files"] as? [[Any]]).map { LogFiles.Part(name: $0[0] as! String, size: ($0[1] as! NSNumber).intValue) }
		}
		func kind(_ one: Object) throws -> LogFiles.Kind { try XCTUnwrap(LogFiles.Kind(rawValue: one["kind"] as! String)) }
		for one in try cases("files", "next") {
			let name = LogFiles.next(try parts(one), try kind(one), day: one["day"] as! String, more: (one["more"] as! NSNumber).intValue)
			XCTAssertEqual(name, one["name"] as? String, "\(one["id"]!)")
		}
		let form = DateFormatter()
		form.locale = Locale(identifier: "en_US_POSIX")
		form.dateFormat = "yyyy-MM-dd"
		for one in try cases("files", "gone") {
			let today = try XCTUnwrap(form.date(from: one["today"] as! String))
			let first = LogFiles.day(LogFiles.calendar.date(byAdding: .day, value: -Tuning.Logs.days, to: today)!)
			let all = try parts(one)
			let gone = LogFiles.gone(all, try kind(one), since: first)
			XCTAssertEqual(gone, (one["gone"] as! [NSNumber]).map { all[$0.intValue] }, "\(one["id"]!)")
		}
	}

	func testLines() throws {
		func number(_ value: Any?) -> Int { (value as? NSNumber)?.intValue ?? 0 }
		func places(_ value: Any?) -> [Double] { (value as? [NSNumber] ?? []).map(\.doubleValue) }
		for one in try cases("lines", "touch") {
			let given = one["given"] as! Object
			let landed = number(given["ms"])
			let touch = Trace.Touch(number(given["n"]), landed: landed)
			(touch.up, touch.late, touch.board) = (number(given["up"]) - landed, number(given["late"]), number(given["board"]))
			(touch.key, touch.level) = (given["key"] as! String, number(given["level"]))
			touch.did = try XCTUnwrap(Trace.Did(rawValue: given["did"] as! String))
			let took = (given["ns"] as? [NSNumber] ?? []).map(\.intValue)
			if !took.isEmpty { (touch.text, touch.offers) = (took[0], took[1]) }
			for point in given["path"] as! [[NSNumber]] {
				let at = point.map(\.doubleValue)
				touch.went((Double(landed) + at[0]) / 1000, x: at[1], y: at[2], pressure: at[3], size: at[4])
			}
			touch.chances = (given["chances"] as? [[Any]] ?? []).map { ($0[0] as! String, ($0[1] as! NSNumber).doubleValue) }
			try same(touch.line, one["line"] as! Object, "\(one["id"]!)")
		}
		for one in try cases("lines", "board") {
			let given = one["given"] as! Object
			let keys = (given["keys"] as! [[Any]]).map { ($0[0] as! String, $0[1] as! String, places(Array($0[2...]))) }
			let line = Trace.board(number(given["board"]), given["id"] as! String, frame: places(given["frame"]), keys: keys)
			try same(line, one["line"] as! Object, "\(one["id"]!)")
		}
		for one in try cases("lines", "write") {
			let given = one["given"] as! Object
			var line = LogLine("write")
			Trace.write(&line, try XCTUnwrap(Trace.By(rawValue: given["by"] as! String)), gone: number(given["gone"]), given["text"] as! String)
			try same(line, one["line"] as! Object, "\(one["id"]!)")
		}
		for one in try cases("lines", "offer") {
			var line = LogLine("offer")
			let tips = ((one["given"] as! Object)["tips"] as! [[Any]]).map { ($0[0] as! String, $0[1] as! String, ($0[2] as? NSNumber)?.intValue) }
			Trace.offer(&line, tips)
			try same(line, one["line"] as! Object, "\(one["id"]!)")
		}
	}

	/// The cases of the computers: a line said again within a few seconds is counted, not written.
	func testRepeats() throws {
		let all = try object(Fixtures.corpus.appendingPathComponent("logger/behaviour_vectors.json"))
		let part = try XCTUnwrap(all["dedup"] as? Object)
		XCTAssertEqual((part["window_seconds"] as? NSNumber)?.intValue, Tuning.Logs.sameMs / 1000)
		for one in try XCTUnwrap(part["cases"] as? [Object]) {
			let id = one["id"] as! String
			let variant = try XCTUnwrap(KeyboardLog.Variant(rawValue: (one["variant"] as? String ?? "info").uppercased()))
			var repeats = KeyboardLog.Repeats()
			let emitted = (one["emit"] as! [String]).flatMap { repeats.lines(variant, "test", $0, at: 100) }
			func expected(_ name: String) -> Int? { (one["expect_\(name)"] as? NSNumber)?.intValue }
			// What reaches the file is also all that explains a crash.
			let delivered = try XCTUnwrap(expected("delivered") ?? expected("ring_entries") ?? (one["then_emit"] == nil ? nil : 1), id)
			XCTAssertEqual(emitted.count, delivered, id)
			if let held = expected("summary_count") { XCTAssertEqual(emitted[1], "[INFO] [logger] ↑ \(held) identical lines suppressed", id) }
			if let held = expected("suppressed") {
				let told = repeats.end()
				XCTAssertEqual(told?.contains("↑ \(held) identical line"), held > 0 ? true : nil, id)
			}
			if let then = one["then_emit"] as? [String] {
				let said = try XCTUnwrap(repeats.lines(.info, "test", then[0], at: 100).first)
				XCTAssertTrue(said.hasPrefix("[\((one["expect_summary_variant"] as! String).uppercased())] [logger] ↑"), id)
			}
		}
		var repeats = KeyboardLog.Repeats()
		XCTAssertEqual(repeats.lines(.info, "a", "b", at: 1), ["[INFO] [a] b"])
		XCTAssertEqual(repeats.lines(.info, "a", "b", at: 2), [])
		XCTAssertEqual(repeats.lines(.info, "a", "b", at: 9), ["[INFO] [logger] ↑ 1 identical line suppressed", "[INFO] [a] b"], "too long after")
	}

	private func log() -> KeyboardLog { KeyboardLog(folder: folder) { XCTFail("\($0)") } }

	/// What a computer reads of an export: each file is one or more gzip members.
	private func opened(_ file: URL) throws -> [Object] {
		let gzip = Process()
		gzip.executableURL = URL(fileURLWithPath: "/usr/bin/env")
		gzip.arguments = ["gzip", "-dc", file.path]
		let pipe = Pipe()
		gzip.standardOutput = pipe
		try gzip.run()
		let out = pipe.fileHandleForReading.readDataToEndOfFile()
		gzip.waitUntilExit()
		XCTAssertEqual(gzip.terminationStatus, 0)
		return try String(decoding: out, as: UTF8.self).split(separator: "\n").map {
			try XCTUnwrap(JSONSerialization.jsonObject(with: Data($0.utf8)) as? Object)
		}
	}

	func testOneFileForAll() throws {
		let log = log()
		var settings = try Fixtures.settings()
		settings["round"] = .number(settings.number("round") + 3)
		settings["row"] = .text("Zoé")
		log.say(.start, "keyboard", "Opening…")
		log.say(.success, "keyboard", "Opened.")
		log.add(LogLine("erase"), .detailed)
		log.say(.error, "keyboard", "Broken \"here\"\n.")
		let header = LogLine.header(
			version: "2.0", release: "18.1", device: "iPhone17,1", screen: (width: 1206, height: 2622, scale: 3), settings, now: Date())
		let file = folder.appendingPathExtension("jsonl.gz")
		defer { try? FileManager.default.removeItem(at: file) }
		try log.gather(header: header, into: file)
		let all = try opened(file)
		XCTAssertEqual(all.compactMap { $0["k"] as? String }, ["header", "log", "log", "log", "erase"])
		XCTAssertEqual(all[0]["system"] as? String, "ios")
		XCTAssertEqual(all[0]["format"] as? Int, Tuning.Logs.format)
		XCTAssertEqual((all[0]["settings"] as? Object)?["round"] as? Int, settings.number("round"))
		XCTAssertFalse(header.written.contains("Zoé"), "a text of the user")
		XCTAssertTrue((all[3]["line"] as! String).hasSuffix("[ERROR] [keyboard] Broken \"here\"\n."))
		XCTAssertGreaterThan(try log.size(.plain), 0)
		log.forget()
		XCTAssertEqual(try log.size(.plain) + log.size(.detailed), 0)
	}

	/// The keyboard types the file in a field of the app, which only its own order gets.
	func testParcel() throws {
		let now = Date()
		let order = Parcel.Order(now: now)
		XCTAssertTrue(Parcel.mayBeOrder(order.code))
		XCTAssertFalse(Parcel.mayBeOrder("Bonjour "))
		XCTAssertTrue(order.stands(in: order.code, now: now.addingTimeInterval(599)))
		XCTAssertFalse(order.stands(in: order.code, now: now.addingTimeInterval(600)), "an old order")
		XCTAssertFalse(order.stands(in: Parcel.Order(now: now).code, now: now), "the order of another app")
		let file = Data((0..<(3 * Parcel.pieceSize + 1)).map { UInt8(truncatingIfNeeded: $0 &* 31) })
		let pieces = Array(Parcel.pieces(of: file, for: order))
		XCTAssertEqual(pieces.count, 4)
		var parcel = Parcel(for: order)
		XCTAssertFalse(parcel.take("Bonjour"), "typed by the user")
		XCTAssertFalse(parcel.take(String(pieces[0].dropLast(8))), "a piece cut on the way")
		XCTAssertFalse(parcel.take(Parcel.pieces(of: file, for: Parcel.Order())[0]), "a piece of another file")
		for piece in pieces.reversed() {
			XCTAssertNil(parcel.whole)
			XCTAssertTrue(parcel.take(piece))
		}
		XCTAssertEqual(parcel.share, 1)
		XCTAssertEqual(parcel.whole, file)
		var empty = Parcel(for: order)
		for piece in Parcel.pieces(of: Data(), for: order) { XCTAssertTrue(empty.take(piece)) }
		XCTAssertEqual(empty.whole, Data())
	}

	// ======= What typing tells =======

	private func model(_ words: WordService? = nil, _ change: (inout Settings) -> Void = { _ in }) throws -> KeyboardModel {
		let model = try Fixtures.model(field, words, change)
		let trace = Trace(clock: { 12.5 }) { self.lines.append($0) }
		model.typist.trace = trace
		trace.start(.text, FieldManners(), isSecret: false)
		model.start(.text)
		return model
	}

	private func written() throws -> [String] {
		try told("write").map { "\($0["by"]!) \($0["gone"]!) \($0["text"] ?? $0["length"]!)" }
	}

	func testCorrectionsAndWhatIsTakenBack() throws {
		let model = try model(Fixtures.words())
		for letter in "maisno" { model.typist.type(String(letter)) }
		model.typist.type(" ")
		XCTAssertEqual(field.before, "maison ")
		let mend = try XCTUnwrap(told("mend").first)
		XCTAssertEqual("\(mend["typed"]!) \(mend["good"]!)", "maisno maison")
		XCTAssertEqual(try written().last, "correction 6 maison ")
		model.typist.back()
		let refuse = try XCTUnwrap(told("refuse").first)
		XCTAssertEqual("\(refuse["typed"]!) \(refuse["good"]!)", "maisno maison")
		XCTAssertTrue(try XCTUnwrap(written().last).hasPrefix("undo "))
		model.typist.back()
		XCTAssertEqual(try told("erase").count, 1)
	}

	/// What the user did not type is only counted, and a closed field says nothing.
	func testWhatIsNeverTold() throws {
		let model = try model()
		model.typist.trace?.writes(.hotstring, gone: 2, "secret")
		model.typist.trace?.writes(.other, gone: 0, "secret")
		XCTAssertEqual(try written(), ["hotstring 2 6", "other 0 6"])
		lines = []
		model.typist.trace?.isAside = true
		model.typist.type("a")
		model.typist.trace?.isAside = false
		for (kind, isSecret) in [(FieldKind.text, true), (.mail, false), (.address, false), (.search, false)] {
			model.typist.trace?.start(kind, FieldManners(), isSecret: isSecret)
			model.typist.type("a")
		}
		model.typist.trace?.start(.text, FieldManners(), isSecret: false)
		model.typist.trace?.leave()
		model.typist.type("a")
		XCTAssertEqual(lines.map(\.written).filter { !$0.contains("\"session\"") }, [])
	}
}
