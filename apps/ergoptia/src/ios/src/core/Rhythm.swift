// apps/ergoptia/src/ios/src/core/Rhythm.swift

import Foundation

/// A vibration as a list of strokes. One of the user's own is written « 25,70,80;25,0,80|Its name »: for each stroke its
/// length and the pause after it in milliseconds, then its force in percent.
public struct Rhythm: Equatable, Sendable {
	public struct Stroke: Equatable, Sendable {
		public var length, pause, force: Int

		public init(length: Int, pause: Int, force: Int) { (self.length, self.pause, self.force) = (length, pause, force) }

		init(_ fields: [Int]) { (length, pause, force) = (fields[0], fields[1], fields[2]) }
	}

	/// How a tap of iOS is felt.
	public enum Weight: String, Decodable, Sendable { case light, medium, heavy }

	/// A tap, and when it comes after the first, in milliseconds.
	public struct Tap: Equatable, Sendable {
		public let at: Int
		public let weight: Weight
		/// How strong its stroke is, from 0 to 1.
		public let force: Double
	}

	public var name: String
	public var strokes: [Stroke]

	public init(name: String, strokes: [Stroke]) { (self.name, self.strokes) = (name, strokes) }

	/// Reads one of the user's own; nil for what is none, or asks for more than a vibration may.
	public init?(_ text: String, limits: FeedbackCatalog.Limits) {
		guard let cut = text.firstIndex(of: "|") else { return nil }
		name = text[text.index(after: cut)...].trimmingCharacters(in: .whitespaces)
		guard !name.isEmpty, name.utf16.count <= limits.name else { return nil }
		strokes = []
		let parts = text[..<cut].split(separator: ";", omittingEmptySubsequences: false)
		guard parts.count <= limits.strokes else { return nil }
		for part in parts {
			let fields = part.split(separator: ",", omittingEmptySubsequences: false)
			guard fields.count == 3, fields.allSatisfy(Rhythm.isNumber) else { return nil }
			let stroke = Stroke(fields.compactMap { Int($0) })
			guard Rhythm.isAllowed(stroke, limits) else { return nil }
			strokes.append(stroke)
		}
		guard lasts <= limits.mostTotal else { return nil }
	}

	private static func isNumber(_ text: Substring) -> Bool {
		(1...4).contains(text.utf8.count) && text.utf8.allSatisfy { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }
	}

	private static func isAllowed(_ stroke: Stroke, _ limits: FeedbackCatalog.Limits) -> Bool {
		(limits.leastLength...limits.mostLength).contains(stroke.length) && stroke.pause <= limits.mostPause
			&& (limits.leastForce...limits.mostForce).contains(stroke.force)
	}

	public var written: String { strokes.map { "\($0.length),\($0.pause),\($0.force)" }.joined(separator: ";") + "|" + name }

	/// The one stroke of the keys, as an event asks it: longer and stronger, or less, than for a letter.
	init(_ base: FeedbackCatalog.Base, force: Int, length: Int, limits: FeedbackCatalog.Limits) {
		func share(_ value: Int, _ by: Double) -> Int { max(1, Int((Double(value) * by).rounded())) }
		self.init(name: "", strokes: [Stroke(length: share(length, base.longer), pause: 0, force: min(limits.mostForce, share(force, base.stronger)))])
	}

	/// How long it is, in milliseconds, the last pause left out.
	public var lasts: Int { strokes.reduce(0) { $0 + $1.length + $1.pause } - (strokes.last?.pause ?? 0) }

	/// The strokes of a rhythm tapped with a finger, from the moments it went down and up, in milliseconds. What is too
	/// long or too much is cut there.
	public static func tapped(down: [Int], up: [Int], force: Int, limits: FeedbackCatalog.Limits) -> [Stroke] {
		var made: [Stroke] = []
		var all = 0
		for i in down.indices.prefix(limits.strokes) {
			let length = max(limits.leastLength, min(limits.mostLength, up[i] - down[i]))
			if all + length > limits.mostTotal { break }
			let pause = i + 1 < down.count ? max(0, min(limits.mostPause, down[i + 1] - up[i])) : 0
			made.append(Stroke(length: length, pause: pause, force: force))
			all += length + pause
		}
		if !made.isEmpty { made[made.count - 1].pause = 0 }
		return made
	}

	/// What iOS can make of it: it gives a keyboard taps alone, so a stroke is one at its beginning, then one more each
	/// time that so long has gone by while it lasts.
	func taps(overall: Int, _ catalog: FeedbackCatalog) -> [Tap] {
		let (devices, whole) = (catalog.devices, catalog.limits.mostForce)
		var made: [Tap] = []
		var at = 0
		for stroke in strokes {
			let force = stroke.force * overall
			let weight: Weight =
				force < devices.light * whole ? .light : force < devices.medium * whole ? .medium : .heavy
			made += stride(from: 0, to: stroke.length, by: devices.tapEach).map {
				Tap(at: at + $0, weight: weight, force: Double(force) / Double(whole * whole))
			}
			at += stroke.length + stroke.pause
		}
		return made
	}
}
