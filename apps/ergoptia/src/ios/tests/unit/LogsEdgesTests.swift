// apps/ergoptia/src/ios/tests/unit/LogsEdgesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// What the logs do at their edges: a finger that writes nothing, a file that refuses, a setting whose days are over.
final class LogsEdgesTests: XCTestCase {
	private typealias Object = [String: Any]

	/// What the log of the device was told.
	private final class Failures: @unchecked Sendable {
		private let lock = NSLock()
		private var all: [String] = []
		var count: Int { lock.withLock { all.count } }
		func add(_ error: Error) { lock.withLock { all.append("\(error)") } }
	}

	private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
	private var lines: [LogLine] = []
	private var time = 1.0

	override func tearDownWithError() throws {
		if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
	}

	private func object(_ line: LogLine) throws -> Object {
		try XCTUnwrap(JSONSerialization.jsonObject(with: Data(line.written.utf8)) as? Object)
	}

	private func told(_ kind: String) throws -> [Object] { try lines.map(object).filter { $0["k"] as? String == kind } }

	/// Logs whose clock the test moves, in a field for sentences.
	private func trace() -> Trace {
		let trace = Trace(clock: { self.time }) { self.lines.append($0) }
		trace.start(.text, FieldManners(), isSecret: false)
		return trace
	}

	private func tip(_ kind: Tip.Kind, _ label: String) -> Tip { Tip(label: label, kind: kind, removed: "") }

	// ======= The fingers =======

	func testATouchFromItsLandingToItsLifting() throws {
		let trace = trace()
		var key = Key(kind: .character)
		key.code = "KeyF"
		let touch = try XCTUnwrap(trace.lands(0.9, on: key, level: 1, board: 2, chances: [("KeyF", 0)]))
		trace.acts(touch) {
			time += 0.25
			_ = trace.offers {
				time += 0.5
				return [tip(.word, "mot")]
			}
			trace.writes(.key, gone: 0, "a")
		}
		trace.lifts(touch, 1.5)
		let line = try XCTUnwrap(told("touch").first)
		XCTAssertEqual("\(line["key"]!) \(line["level"]!) \(line["board"]!) \(line["late"]!) \(line["up"]!)", "KeyF 1 2 100 600")
		XCTAssertEqual(line["us"] as? [Int], [250_000, 500_000])
		XCTAssertEqual(try told("write").first?["touch"] as? Int, line["n"] as? Int)
		trace.acts(nil) { trace.writes(.key, gone: 0, "b") }
		XCTAssertNil(try told("write").last?["touch"], "a key no finger pressed")
		let space = try XCTUnwrap(trace.lands(1, on: Key(kind: .space), level: 0, board: 2, chances: []))
		XCTAssertEqual(space.key, "space")
		trace.leave()
		trace.lifts(space, 2)
		XCTAssertEqual(try told("touch").count, 1, "the field was left meanwhile")
		XCTAssertNil(trace.lands(1, on: key, level: 0, board: 0, chances: []))
		_ = Trace { _ in XCTFail("nothing happened") }
	}

	func testTheSameKeysAreToldOnceInAWhile() throws {
		let trace = trace()
		let keys = { [(key: Key(kind: .space), sign: " ")] }
		XCTAssertEqual(trace.board("a", frame: [1, 2], keys: keys), 1)
		XCTAssertEqual(trace.board("a", frame: [1, 2], keys: keys), 1)
		time += Double(Tuning.Logs.boardMs) / 1000
		XCTAssertEqual(trace.board("a", frame: [1, 2], keys: keys), 2)
		XCTAssertEqual(trace.board("b", frame: [1, 2], keys: keys), 3)
		XCTAssertEqual(try told("board").count, 3)
		trace.leave()
		XCTAssertEqual(trace.board("c", frame: [], keys: keys), 0)
	}

	/// A name, an address, a copy or what a hotstring writes is offered without a word of it.
	func testWhatTheBarOffers() throws {
		let trace = trace()
		let kinds: [Tip.Kind] = [
			.word, .drawn, .instead(after: ""), .correction, .keep, .emoji, .hotstring(left: "x"), .name, .address, .sum, .copied("x"), .saved("x"), .lesson,
			.changed("x"), .pad, .signals,
		]
		let tips = kinds.enumerated().map { tip($1, "w\($0)") }
		for _ in 0..<2 { XCTAssertEqual(trace.offers { tips }, tips) }
		let offers = try told("offer")
		XCTAssertEqual(offers.count, 1, "the same words are told once")
		let said = try XCTUnwrap(offers.first?["tips"] as? [[String]])
		XCTAssertEqual(said, [["word", "w0"], ["word", "w1"], ["word", "w2"], ["correction", "w3"], ["typed", "w4"], ["emoji", "w5"]])
		trace.leave()
		XCTAssertEqual(trace.offers { [tip(.word, "autre")] }.count, 1)
		trace.erases()
		trace.mends("a", "b")
		XCTAssertEqual(lines.count, 2, "a session and an offer")
	}

	func testTheFieldThatLooksForSomething() throws {
		let trace = trace()
		var manners = FieldManners()
		manners.isSearch = true
		trace.start(.text, manners, isSecret: false)
		XCTAssertEqual(try told("session").map { $0["field"] as? String }, ["text", "search"])
		trace.start(.numbers(sign: nil), FieldManners(), isSecret: false)
		XCTAssertEqual(try told("session").count, 2)
	}

	/// Kept as it was typed, before Space changed it.
	func testAWordKeptIsARefusal() throws {
		let field = Field()
		let model = try Fixtures.model(field, Fixtures.words())
		model.typist.trace = trace()
		model.start(.text)
		for letter in "maisno" { model.typist.type(String(letter)) }
		model.typist.take(Tip(label: "maisno", kind: .keep, removed: "maisno"))
		let refuse = try XCTUnwrap(told("refuse").first)
		XCTAssertEqual("\(refuse["typed"]!) \(refuse["good"]!)", "maisno maison")
	}

	// ======= The board =======

	func testHowABoardIsCalled() throws {
		let model = try Fixtures.model(Field(), nil)
		model.start(.text)
		XCTAssertEqual(model.boardName(.left), "\(model.typist.layout.id)/\(model.mode)/letters-left")
		let own = try Data(contentsOf: Fixtures.resources.appendingPathComponent("layouts/ergopti.json"))
		model.typist.layout = try Layout(id: "own-zorglub", json: own)
		XCTAssertTrue(model.boardName(.full).hasPrefix("own/"))
		let letter = try XCTUnwrap(model.board.keys.first { $0.code == "KeyF" })
		XCTAssertEqual(model.sign(letter), model.typist.layout.value("KeyF", []))
		XCTAssertEqual(model.sign(Key(kind: .character)), "", "a key that writes nothing")
		XCTAssertEqual(model.sign(Key(kind: .space)), "")
		let mirrored = try Fixtures.model(Field(), nil) { $0.layout = "board-thumb" }
		mirrored.setWidth(390, centerMargin: 0)
		mirrored.setHand(isLeft: true)
		XCTAssertTrue(mirrored.boardName(.left).hasSuffix("-mirrored"))
	}

	func testTheLayerOfAKey() throws {
		let model = try Fixtures.model(Field(), nil) { $0["caps"] = .flag(false) }
		model.start(.text)
		XCTAssertEqual(model.levelNumber, 0)
		_ = model.press(Key(kind: .shift), time: 1)
		XCTAssertEqual(model.levelNumber, 1)
		_ = model.press(Key(kind: .alt), time: 2)
		XCTAssertEqual(model.levelNumber & 2, 2)
	}

	func testTheKeysAFingerMayHaveMeant() throws {
		let model = try Fixtures.model(Field(), nil)
		model.start(.text)
		let key = try XCTUnwrap(model.board.keys.first { $0.code == "KeyF" })
		let (x, y) = (key.x + key.width / 2, key.y + 0.5)
		let chances = model.chances(atX: x, y: y, likely: [:], ratio: 1, time: 0)
		XCTAssertEqual(chances.max { $0.chance < $1.chance }?.key, "KeyF")
		_ = model.press(Key(kind: .page), time: 1)
		XCTAssertTrue(model.chances(atX: x, y: y, likely: [:], ratio: 1, time: 2).isEmpty, "the signs are not guessed")
	}

	// ======= What it costs =======

	func testThePicturesAndTheMemory() throws {
		let trace = trace()
		trace.draws(turn: 0.01) { time += 0.002 }
		trace.draws(turn: 0.01) { time += 0.03 }
		trace.hides(1234)
		let frames = try XCTUnwrap(told("frames").first)
		XCTAssertEqual(["n", "slow", "mean", "worst"].map { frames[$0] as? Int }, [2, 1, 16_000, 30_000])
		XCTAssertEqual(try told("memory").first?["native"] as? Int, 1234)
		trace.hides(nil)
		XCTAssertEqual(try [told("frames").count, told("memory").count], [1, 1])
		let phase = try object(.phase("data", from: 0.5, took: 0.25))
		XCTAssertEqual("\(phase["name"]!) \(phase["from"]!) \(phase["us"]!)", "data 500000 250000")
	}

	// ======= The setting =======

	func testTheDetailedLogsEndByThemselves() throws {
		var settings = try Fixtures.settings()
		let (now, day) = (Date(), 86_400.0)
		settings.boundLogs(now)
		XCTAssertNil(settings.detailedUntil(now), "off")
		settings[Settings.detailedLogs] = .flag(true)
		XCTAssertNil(settings.detailedUntil(now), "not tied yet")
		settings.boundLogs(now)
		let end = try XCTUnwrap(settings.detailedUntil(now))
		XCTAssertEqual(end.timeIntervalSince(now), Double(Tuning.Logs.detailedDays) * day, accuracy: 1)
		settings.boundLogs(now.addingTimeInterval(-10 * day))
		XCTAssertLessThan(try XCTUnwrap(settings.detailedUntil(now.addingTimeInterval(-10 * day))), end, "a clock put back")
		settings.boundLogs(end.addingTimeInterval(1))
		XCTAssertFalse(settings.flag(Settings.detailedLogs))
		XCTAssertNil(settings.detailedUntil(now))
		settings.forgottenLogs = now
		XCTAssertEqual(settings.forgottenLogs, now)
	}

	/// The header tells the switches, the numbers and the choices, in their order, and no text of the user.
	func testTheSettingsOfTheHeader() throws {
		var settings = try Fixtures.settings()
		settings["row"] = .text("Zoé")
		settings["round"] = .number(settings.number("round") + 1)
		settings["look"] = .text("flat")
		settings["caps"] = .flag(!settings.flag("caps"))
		let header = LogLine.header(version: "2", release: "18", device: "x", screen: (width: 1, height: 2, scale: 3), settings, now: Date())
		let told = try XCTUnwrap(object(header)["settings"] as? Object)
		XCTAssertEqual(told.keys.sorted(), ["caps", "look", "round"])
		XCTAssertEqual(told["look"] as? String, "flat")
		XCTAssertEqual(told["caps"] as? Bool, settings.flag("caps"))
	}

	// ======= The files =======

	private func log(_ failures: Failures = Failures()) -> KeyboardLog { KeyboardLog(folder: folder) { failures.add($0) } }

	private func parts() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() }

	func testABatchGoesAtOnceAndADayHasOneFile() throws {
		let log = log()
		XCTAssertEqual(try log.taken().size, 0)
		for _ in 0..<Tuning.Logs.batch { log.add(LogLine("erase"), .detailed) }
		XCTAssertGreaterThan(try log.size(.detailed), 0)
		let first = try log.size(.detailed)
		log.add(LogLine("erase"), .detailed)
		log.flush()
		XCTAssertGreaterThan(try log.size(.detailed), first)
		XCTAssertEqual(try parts().count, 1)
		for _ in 0..<3 { log.say(.info, "test", "said again") }
		log.wait()
		let taken = try log.taken()
		XCTAssertTrue(taken.isDetailed && taken.size > first)
		let file = folder.appendingPathComponent("all.gz")
		try log.gather(header: nil, into: file)
		XCTAssertEqual(try Data(contentsOf: file).count, taken.size, "nothing before the logs of the other process")
		XCTAssertTrue(KeyboardLog.Variant.debug.isFine && !KeyboardLog.Variant.info.isFine)
	}

	func testTheOldFilesGo() throws {
		let (files, now) = (LogFiles(folder: folder), Date())
		let old = try XCTUnwrap(LogFiles.calendar.date(byAdding: .day, value: -Tuning.Logs.days - 1, to: now))
		try files.add("a line\n", .plain, old)
		XCTAssertEqual(try parts().count, 1)
		try files.add("a line\n", .plain, now)
		XCTAssertEqual(try parts().count, 1)
		XCTAssertTrue(try XCTUnwrap(parts().first).contains(LogFiles.day(now)))
	}

	/// The place of the logs is taken, then locked: the device is told, and the keyboard goes on.
	func testAPlaceThatRefuses() throws {
		let failures = Failures()
		let taken = KeyboardLog(folder: folder) { failures.add($0) }
		try Data([0]).write(to: folder)
		taken.say(.error, "test", "lost")
		taken.wait()
		XCTAssertEqual(failures.count, 1)
		try FileManager.default.removeItem(at: folder)
		try FileManager.default.createDirectory(at: folder.appendingPathComponent("logs"), withIntermediateDirectories: true)
		let locked = KeyboardLog(folder: folder.appendingPathComponent("logs")) { failures.add($0) }
		try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
		locked.forget()
		locked.wait()
		try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
		XCTAssertEqual(failures.count, 2)
	}

	func testALineHoldsAnySign() throws {
		var line = LogLine("test")
		let text = "\\ \"\n\u{1}\u{2028}é"
		line.add("text", text)
		line.add("on", [.flag(true)])
		line.add("none", [.measure(.nan, decimals: 1), .measure(1.25, decimals: 1)])
		let read = try object(line)
		XCTAssertEqual(read["text"] as? String, text)
		XCTAssertEqual(read["on"] as? [Bool], [true])
		XCTAssertEqual((read["none"] as? [Double])?.first, 0)
		XCTAssertFalse(line.written.dropLast().contains("\n") || line.written.contains("\u{2028}"), "a reader by lines")
	}

	/// More than one block of gzip.
	func testALongFile() throws {
		let data = Data((0..<70_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
		let file = folder.appendingPathExtension("gz")
		defer { try? FileManager.default.removeItem(at: file) }
		try Gzip.stream(data).write(to: file)
		let gzip = Process()
		gzip.executableURL = URL(fileURLWithPath: "/usr/bin/env")
		gzip.arguments = ["gzip", "-dc", file.path]
		let pipe = Pipe()
		gzip.standardOutput = pipe
		try gzip.run()
		XCTAssertEqual(pipe.fileHandleForReading.readDataToEndOfFile(), data)
		gzip.waitUntilExit()
		XCTAssertEqual(gzip.terminationStatus, 0)
		XCTAssertEqual(Parcel(for: Parcel.Order()).share, 0, "no piece yet")
	}
}
