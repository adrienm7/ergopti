// apps/ergoptia/src/ios/src/core/Tone.swift

import Foundation

/// A color, and what derives others from it.
public struct Tone: Equatable, Codable, Sendable {
	public let red, green, blue: Double

	public static let white = Tone(red: 1, green: 1, blue: 1)
	public static let black = Tone(red: 0, green: 0, blue: 0)

	init(red: Double, green: Double, blue: Double) {
		self.red = red
		self.green = green
		self.blue = blue
	}

	/// - Parameter hex: « 6cb6ff ».
	public init?(hex: String) {
		guard hex.count == 6, let value = Int(hex, radix: 16) else { return nil }
		func part(_ shift: Int) -> Double { Double(value >> shift & 255) / 255 }
		self.init(red: part(16), green: part(8), blue: part(0))
	}

	/// « #6cb6ff ».
	public var hex: String { parts.reduce("#") { $0 + String(format: "%02x", Int(($1 * 255).rounded())) } }

	/// - Parameter hue: In degrees.
	init(hue: Double, saturation: Double, value: Double) {
		func part(_ offset: Double) -> Double {
			let k = (offset + hue / 60).truncatingRemainder(dividingBy: 6)
			return value - value * saturation * max(0, min(k, 4 - k, 1))
		}
		self.init(red: part(5), green: part(3), blue: part(1))
	}

	/// A color of the shared data, « #6cb6ff ».
	public init(from decoder: Decoder) throws {
		let text = try decoder.singleValueContainer().decode(String.self)
		guard text.hasPrefix("#"), let tone = Tone(hex: String(text.dropFirst())) else { throw KeyboardDataError("no color: \(text)") }
		self = tone
	}

	public func encode(to encoder: Encoder) throws {
		var box = encoder.singleValueContainer()
		try box.encode(hex)
	}

	private var parts: [Double] { [red, green, blue] }

	func mixed(with other: Tone, _ share: Double) -> Tone {
		func part(_ path: KeyPath<Tone, Double>) -> Double { self[keyPath: path] * (1 - share) + other[keyPath: path] * share }
		return Tone(red: part(\.red), green: part(\.green), blue: part(\.blue))
	}

	/// The relative luminance of WCAG.
	var luminance: Double {
		zip(parts, [0.2126, 0.7152, 0.0722]).reduce(0) { sum, part in
			let (value, weight) = part
			return sum + weight * (value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4))
		}
	}

	public func contrast(with other: Tone) -> Double {
		let (a, b) = (luminance, other.luminance)
		return (max(a, b) + 0.05) / (min(a, b) + 0.05)
	}

	/// The color itself, or its nearest shade that reaches this contrast.
	func readable(on ground: Tone, _ least: Double) -> Tone {
		let end = Tone.black.contrast(with: ground) >= Tone.white.contrast(with: ground) ? Tone.black : .white
		for step in 0..<Tone.steps {
			let tried = shaded(toward: end, Double(step) / Double(Tone.steps))
			if tried.contrast(with: ground) >= least { return tried }
		}
		return end
	}

	/// The same hue, fuller or brighter; a gray stays one.
	func shade(saturation: Double, value: Double) -> Tone {
		let high = parts.max()!
		let range = high - parts.min()!
		let isGray = high == 0 || range / high < Tone.gray
		return Tone(hue: hue, saturation: isGray ? (high == 0 ? 0 : range / high) : saturation, value: value)
	}

	/// In degrees; 0 for a gray.
	private var hue: Double {
		let high = parts.max()!
		let range = high - parts.min()!
		if range == 0 { return 0 }
		let sixth = high == red
			? (green - blue) / range : high == green ? 2 + (blue - red) / range : 4 + (red - green) / range
		return (sixth * 60 + 360).truncatingRemainder(dividingBy: 360)
	}

	/// The dark or the light text, whichever reads best on a color.
	static func ink(on ground: Tone) -> Tone { neutral.contrast(with: ground) >= Tone.white.contrast(with: ground) ? neutral : .white }

	/// The dark one, which no pure black is: every gray of the keyboard comes from it.
	static let neutral = Tone(hex: "14171a")!

	private static let steps = Tuning.Palette.steps
	/// Under this saturation a color is a gray, which must not take a hue.
	private static let gray = Tuning.Palette.gray

	/// A darker shade stays vivid, where black alone would turn orange into brown.
	func shaded(toward end: Tone, _ share: Double) -> Tone {
		if end == .white { return mixed(with: end, share) }
		let high = parts.max()!
		let range = high - parts.min()!
		guard high > 0, range / high > Tone.gray else { return mixed(with: end, share) }
		return Tone(hue: hue, saturation: min(1, range / high + share), value: high * (1 - share))
	}
}
