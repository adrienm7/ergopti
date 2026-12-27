// apps/ergoptia/src/ios/tests/unit/DrawnTests.swift

import XCTest

@testable import KeyboardCore

/// Words drawn over the keys, by hands of the public traces, as GlideTest.java holds Android to them.
final class DrawnTests: XCTestCase {
	/// The least share of the traces whose word is the first one, then among the three first, in percent. It only rises.
	private static let first = 83
	private static let among = 92
	/// Fewer known words would prove little.
	private static let enough = 250

	private func plain(_ word: String) -> String {
		word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter { ("a"..."z").contains($0) }
	}

	func testRealTracesFindTheirWord() throws {
		var keys: [String: [String: (x: Float, y: Float, half: Float)]] = [:]
		for line in try Fixtures.traces("futo-keys.tsv") {
			keys[line[0], default: [:]][line[1]] = (Float(line[2])!, Float(line[3])!, Float(line[4])!)
		}
		let words = try Fixtures.words(offered: ["fr", "en"], drawn: ["fr", "en"])
		var (all, first, among) = (0, 0, 0)
		let started = Date()
		for line in try Fixtures.traces("futo-swipes.tsv") where words.knows(line[2]) {
			let places = keys[line[0]]!
			// The width of a key is the unit: the heights are told in heights of the keyboard.
			let wide = 2 * places["a"]!.half
			let tall = Float(line[4])! / Float(line[3])! / wide
			let trace = line[6].split(separator: " ").map { point -> SIMD2<Float> in
				let sides = point.split(separator: ",").map { Float($0)! }
				return SIMD2(sides[0] / wide, sides[1] * tall)
			}
			let found = try words.drawn(
				trace, keys: places.mapValues { SIMD2($0.x / wide, $0.y * tall) }, after: line[5], names: [])
			all += 1
			if let rank = found.prefix(3).firstIndex(where: { plain($0) == plain(line[2]) }) {
				among += 1
				if rank == 0 { first += 1 }
			}
		}
		let said = "\(first) first and \(among) among three, of \(all), in \(Int(Date().timeIntervalSince(started) * 1000 / Double(all))) ms each"
		print("DrawnTests: \(said)")
		XCTAssertGreaterThan(all, DrawnTests.enough)
		XCTAssertGreaterThanOrEqual(100 * first, DrawnTests.first * all, said)
		XCTAssertGreaterThanOrEqual(100 * among, DrawnTests.among * all, said)
	}

	private let field = Field()

	private func model() throws -> KeyboardModel { try Fixtures.model(field, Fixtures.words(drawn: ["fr"])) }

	/// Draws a word through the middle of its keys.
	private func draw(_ word: String, _ model: KeyboardModel) throws -> Bool {
		let way = try word.map { letter in
			let key = try XCTUnwrap(
				model.board.keys.first { $0.code.flatMap { model.typist.layout.value($0, []) } == String(letter) }, "\(letter)")
			return (x: key.x + key.width / 2, y: key.y + key.height / 2)
		}
		let steps: Float = 8
		let trace = zip(way, way.dropFirst()).flatMap { from, to in
			(0...Int(steps)).map { i in
				let share = Float(i) / steps
				return (x: from.x + (to.x - from.x) * share, y: from.y + (to.y - from.y) * share)
			}
		}
		return try model.draw(trace, ratio: 1.3)
	}

	func testWordsAreWrittenOneAfterTheOther() throws {
		let model = try model()
		model.capitalize()
		XCTAssertTrue(try draw("bonjour", model))
		XCTAssertEqual(field.before, "Bonjour")
		XCTAssertTrue(try draw("maison", model))
		XCTAssertEqual(field.before, "Bonjour maison")
		model.typist.type(",")
		XCTAssertTrue(try draw("merci", model))
		XCTAssertEqual(field.before, "Bonjour maison, merci")
		model.typist.back()
		XCTAssertEqual(field.before, "Bonjour maison,", "Backspace takes the word back whole")
		XCTAssertTrue(try draw("été", model))
		XCTAssertTrue(field.before.hasSuffix(" été"), field.before)
	}

	func testTheBarOffersWhatElseItCouldBe() throws {
		let model = try model()
		XCTAssertTrue(try draw("maison", model))
		let other = try XCTUnwrap(model.typist.tips().first)
		XCTAssertEqual(other.kind, .drawn)
		model.take(other)
		XCTAssertEqual(field.before.lowercased(), other.label.lowercased())
		model.typist.type(" ")
		XCTAssertFalse(model.typist.tips().contains { $0.kind == .drawn })
	}

	func testANameIsDrawnAsItIsWritten() throws {
		let model = try model()
		model.typist.names = Names(["Marie Kowalczyk", "Rose"])
		field.before = "avec "
		XCTAssertTrue(try draw("kowalczyk", model))
		XCTAssertEqual(field.before, "avec Kowalczyk")
	}

	func testNothingIsWrittenWithoutKeysNorInAnAddress() throws {
		let model = try model()
		let trace: [SIMD2<Float>] = [[0, 0], [4, 5], [-3, 6]]
		XCTAssertFalse(try model.typist.draw(trace, keys: [:]) { $0 })
		XCTAssertEqual(field.before, "")
		model.start(.address)
		XCTAssertFalse(model.canDraw)
		XCTAssertFalse(try Fixtures.model(field, Fixtures.words()).canDraw, "turned off")
	}
}
