// apps/ergoptia/src/ios/tests/unit/BoardVectorsTests.swift

import ErgoptiDictionary
import Foundation
import XCTest

@testable import KeyboardCore

/// The silences of a test, which pass when it says so.
final class HandClock: Pause {
	private var left = 0
	private var then: (() -> Void)?

	func wait(_ milliseconds: Int, _ then: @escaping () -> Void) { (left, self.then) = (milliseconds, then) }
	func stop() { then = nil }

	/// Lets this time pass; what is called may wait again within it.
	func pass(_ milliseconds: Int) {
		var rest = milliseconds
		while let then, left <= rest {
			rest -= left
			self.then = nil
			then()
		}
		left -= rest
	}
}

/// The cases of the boards of big keys that both phones answer: what a finger did, which key it meant, and what each way
/// to write makes of it. BoardVectorsTest.java replays the same file, which says how each line reads.
final class BoardVectorsTests: XCTestCase {
	/// A letter of a big key counts up to this far from it, and a slide goes this share of a key.
	private static let reach: Float = 26
	private static let slide: Float = 0.28
	private static let circle: (center: SIMD2<Float>, rest: Float) = ([100, 100], 30)

	private func same(_ group: String, least: Int, _ answer: ([String]) throws -> String) throws {
		let data = try Data(contentsOf: Fixtures.out.appendingPathComponent("cases/board_vectors.json"))
		let all = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
		let cases = try XCTUnwrap(all[group] as? [[String]])
		XCTAssertGreaterThanOrEqual(cases.count, least)
		for item in cases { XCTAssertEqual(try answer(item[0].components(separatedBy: " | ")), item[1], "\(group): \(item[0])") }
	}

	/// Two digits, a half always going up: each language rounds it its own way.
	private func number(_ value: Double) -> String {
		let text = String(format: "%.2f", (value * 100 + 0.5).rounded(.down) / 100)
		return text == "-0.00" ? "0.00" : text
	}

	private func number(_ value: Float) -> String { number(Double(value)) }

	/// « x y, x y… ».
	private func points(_ text: String) -> [SIMD2<Float>] {
		text.components(separatedBy: ", ").map { point in
			let at = point.split(separator: " ").map { Float($0)! }
			return SIMD2(at[0], at[1])
		}
	}

	private func follow(_ points: [SIMD2<Float>], least: Float) -> Stroke {
		var stroke = Stroke(x: points[0].x, y: points[0].y, least: least)
		for point in points.dropFirst() { stroke.to(x: point.x, y: point.y) }
		return stroke
	}

	func testStrokes() throws {
		try same("strokes", least: 15) { f in
			let stroke = follow(points(f[1]), least: Float(f[0])!)
			return stroke.staysOnKey ? stroke.kind.rawValue : "\(stroke.kind.rawValue) \(number(stroke.side))"
		}
	}

	func testTurns() throws {
		try same("turns", least: 6) { f in
			var turns = Turns(f[0])
			for step in f[1].components(separatedBy: ", ") {
				let part = step.split(separator: " ")
				switch part[0] {
				case "settle": turns.settle()
				case "drop": turns.drop()
				default: turns.slid(Int(part[0])!, away: Double(part[1])!)
				}
			}
			// Android keeps nothing before something was learned.
			let isNew = f[0].isEmpty && !turns.isChanged
			return (isNew ? "" : turns.saved) + " |" + (0..<Stroke.sides).map { " " + number(turns.of($0)) }.joined()
		}
	}

	/// A board on the screen: « name width row hand ».
	private struct Shown {
		let layout: Layout
		let big: BigBoard
		let keys: [Key]
		let unit: SIMD2<Float>
		let isMirrored: Bool

		init(_ text: String) throws {
			let f = text.split(separator: " ").map(String.init)
			layout = try Fixtures.layout(f[0])
			big = try XCTUnwrap(layout.big)
			let width = Float(f[1])!
			unit = SIMD2(big.column(width), Float(f[2])!)
			isMirrored = f[3] == "left" && !big.isHalved
			keys = big.keys(gap: big.isHalved ? width / unit.x - big.columns : 0, isMirrored: isMirrored, needsGlobe: false)
		}

		func area(_ key: Key) -> Area {
			Area(left: key.x * unit.x, top: key.y * unit.y, width: key.width * unit.x, height: key.height * unit.y)
		}

		func at(_ point: SIMD2<Float>) -> Int? {
			let away = keys.map { big.distance($0, area($0), unit: unit, isMirrored: isMirrored, to: point) }
			guard let least = away.min(), least <= BoardVectorsTests.reach else { return nil }
			return away.firstIndex(of: least)
		}
	}

	func testTouches() throws {
		try same("touches", least: 150) { f in
			let shown = try Shown(f[0])
			let points = points(f[2])
			guard let place = shown.at(points[0]) else { return "nothing" }
			let key = shown.keys[place]
			guard key.kind == .character, let code = key.code else { return "\(place)" }
			let stroke = follow(points, least: BoardVectorsTests.slide * min(shown.unit.x, shown.unit.y))
			let level = Layout.Level(rawValue: Int(f[1])!)
			let meant = shown.big.meant(key, stroke, level, in: shown.layout, turns: Turns(), isMirrored: shown.isMirrored)
			let value = shown.big.value(meant.code, level, in: shown.layout).map { stroke.isCapital ? Casing.upper($0) : $0 }
			let text = value?.replacingOccurrences(of: "\u{2}", with: "+").replacingOccurrences(of: "\u{3}", with: "*")
			let fell = shown.big.fell(code, stroke)
			return "\(place) \(text ?? "nothing") \(number(fell.x)) \(number(fell.y))"
		}
	}

	func testSides() throws {
		try same("sides", least: 20) { f in
			let shown = try Shown(f[0])
			let key = shown.keys[Int(f[1])!]
			let middle = shown.big.middle(key, shown.area(key), unit: shown.unit, isMirrored: shown.isMirrored)
			var all = ["\(number(middle.x)) \(number(middle.y))"]
			for side in 0..<Stroke.sides {
				let code = shown.big.side(key, side, isMirrored: shown.isMirrored)
				guard let value = shown.layout.value(code, []) else { continue }
				let at = shown.big.spot(key, side, shown.area(key), unit: shown.unit, isMirrored: shown.isMirrored)
				all.append("\(value) \(number(at.x)) \(number(at.y))" + (shown.big.isSeldom(code) ? " seldom" : ""))
			}
			return all.joined(separator: ", ")
		}
	}

	func testNeighbours() throws {
		try same("neighbours", least: 5) { f in
			let shown = try Shown(f[0])
			return shown.big.neighbours(shown.keys, in: shown.layout, isMirrored: shown.isMirrored).map { key in
				// The engine keeps what a key is to itself.
				let parts = Dictionary(uniqueKeysWithValues: Mirror(reflecting: key).children.map { ($0.label!, $0.value) })
				let place = ["left", "top"].map { number(parts[$0] as! Float) }
				return ([String(decoding: [parts["letter"] as! UInt16], as: UTF16.self)] + place).joined(separator: " ")
			}.joined(separator: ", ")
		}
	}

	private final class Heard: WayHost {
		var said = ""
		func wrote(_ text: String) { said += text }
		func refused() { said += "✗" }
		func ended() {}
		func sounds(_ milliseconds: Int) {}
	}

	private func way(_ kind: String, _ settings: Settings, _ pause: Pause, _ host: WayHost, _ likely: @escaping () -> [String: Float]) throws -> Way {
		let boards = ["morse": "morse-two", "braille": "braille", "chords": "chords", "loops": "loops", "pen": "pen"]
		switch try XCTUnwrap(Fixtures.layout("board-\(boards[kind]!)").big?.signals) {
		case .morse(let code): return Morse(code, silence: settings.number("morsePause"), isHeard: false, pause: pause, host: host)
		case .braille(let code):
			return Braille(code, silence: settings.number("braillePause"), pause: pause, line: nil, host: host)
		case .chords(let table): return Chords(table, host: host)
		case .loops(let table): return Loops(table, isSpaced: settings.flag("loopSpace"), host: host)
		case .pen(let net): return Pen(net, silence: settings.number("penPause"), pause: pause, likely: likely, host: host)
		}
	}

	func testWays() throws {
		let usual = try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)))
		try same("ways", least: 25) { f in
			var settings = usual
			for set in f[1].split(separator: " ") {
				let part = set.split(separator: "=").map(String.init)
				settings[part[0]] = part[1] == "true" ? .flag(true) : .number(Int(part[1])!)
			}
			let (clock, heard) = (HandClock(), Heard())
			let rest = Rest(clock)
			var likely: [String: Float] = [:]
			let way = try way(f[0], settings, rest, heard) { likely }
			return f[2].components(separatedBy: " / ").map { step in
				heard.said = ""
				let words = step.split(separator: " ").map(String.init)
				switch step {
				case _ where words.last == "ms": clock.pass(Int(words[0])!)
				case "<": if !way.back() { heard.said = "←" }
				case "!": way.end()
				case "?": way.clear()
				case "v", "^": rest.touched(step == "v")
				case _ where words[0] == "likely":
					likely = Dictionary(uniqueKeysWithValues: words.dropFirst().map { (String($0.first!), Float($0.dropFirst())!) })
				case _ where words.count > 1:
					way.takes(words[0])
					(way as? Pen)?.takes(words[0], points(String(step.dropFirst(2))))
				default: way.takes(step)
				}
				return heard.said + way.offers.map { " [\($0)]" }.joined()
			}.joined(separator: " / ")
		}
	}

	func testLoops() throws {
		guard case .loops(let table) = try Fixtures.layout("board-loops").big?.signals else { return XCTFail("no loops") }
		let letters = Signal.value("@")
		try same("loops", least: 10) { f in
			let points = points(f[0])
			var loop = Loop(table.ring, center: BoardVectorsTests.circle.center, rest: BoardVectorsTests.circle.rest, at: points[0])
			let ended = points.dropFirst().flatMap { loop.to($0) }.map { $0.map { table.text(letters, $0) } ?? "?" }
			let now = loop.now.map { table.text(letters, $0) } ?? "-"
			return ended.map { $0 + " " }.joined() + "| \(now)" + (loop.ends ? " ends" : "")
		}
	}

	func testScans() throws {
		try same("scans", least: 5) { f in
			var count = 0
			let rows = f[0].split(separator: " ").map { size -> [Scan.Target] in
				defer { count += Int(size)! }
				return (count..<count + Int(size)!).map(Scan.Target.key)
			}
			let clock = HandClock()
			let scan = Scan(step: 1000, pause: clock, rows: { rows }, lit: {})
			return f[1].split(separator: " ").map { step in
				var said = ""
				if step != "p" {
					clock.pass(Int(step)!)
				} else if case .key(let key) = scan.press() {
					said = "\(key)!"
					scan.start()
				}
				return said + (0..<count).filter { scan.lights(.key($0)) }.map { " \($0)" }.joined()
			}.joined(separator: " / ")
		}
	}

	private final class Page: Guess.Host {
		var before: String
		let search: KeySearch?
		let context: Context

		init(_ before: String, _ search: KeySearch?, _ context: Context) { (self.before, self.search, self.context) = (before, search, context) }

		func found(_ before: String, count: Int) -> [KeySearch.Found] { search?.words(context, count: count) ?? [] }
		func write(_ removed: Int, _ text: String) { before = before.dropLast(removed) + text }
	}

	func testGuesses() throws {
		let letters = try Letters(Fixtures.text("words/charset.txt"))
		let rules = try Rules(Fixtures.text("words/context.toml"))
		let start = Context(before: "", signs: try rules.signs(["fr"]), letters: letters)
		try same("guesses", least: 10) { f in
			let user = try UserWords(letters, rules)
			for word in f[0].split(separator: " ") { user.keep(Array(word.utf16)) }
			let search = f[0].isEmpty ? nil : try KeySearch(letters: letters, rules: rules, languages: [], user: user)
			let page = Page(f[1], search, start)
			let guess = Guess(host: page)
			var now = 0.0
			return f[2].split(separator: " ").map { key in
				now += 0.1
				if key == "<" {
					if !guess.back() { page.before.removeLast() }
				} else if key.first == "=" {
					page.before += key.dropFirst().replacingOccurrences(of: "_", with: " ")
				} else if let silence = Double(key) {
					now += silence / 1000
				} else if !guess.takes(key.replacingOccurrences(of: "+", with: "\u{2}"), time: now) {
					page.before += key
				}
				return page.before + (guess.words.isEmpty ? "" : " [\(guess.words.joined(separator: " "))]")
			}.joined(separator: " / ")
		}
	}
}
