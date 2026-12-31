// apps/ergoptia/src/ios/src/core/Behind.swift

import Foundation

/// How dark and how bright a picture gets behind the keys. Every key of a board hides it alike, as much as the spot where
/// it is hardest to read asks for: neighbors that differ would look broken. The same cases judge it on Android
/// (key_opacity_vectors.json).
public struct Behind: Equatable, Sendable {
	private static let bytes = 4 // system-api: a point of a CGContext in RGBX

	/// The darkest and the brightest value of each channel.
	public let low, high: Tone

	public init(low: Tone, high: Tone) { (self.low, self.high) = (low, high) }

	/// - Parameters:
	///   - pixels: Four bytes for each point: red, green, blue, and one that is not read.
	///   - row: The bytes of a line of points.
	public init(_ pixels: UnsafeBufferPointer<UInt8>, width: Int, height: Int, row: Int) {
		var (low, high) = (SIMD4<UInt8>(repeating: .max), SIMD4<UInt8>(repeating: 0))
		for y in 0..<height {
			for at in stride(from: y * row, to: y * row + width * Behind.bytes, by: Behind.bytes) {
				let point = SIMD4(pixels[at], pixels[at + 1], pixels[at + 2], 0)
				low = pointwiseMin(low, point)
				high = pointwiseMax(high, point)
			}
		}
		func tone(_ point: SIMD4<UInt8>) -> Tone {
			Tone(red: Double(point.x) / 255, green: Double(point.y) / 255, blue: Double(point.z) / 255)
		}
		self.init(low: tone(low), high: tone(high))
	}

	/// How opaque a key must be for its sign to read wherever it is, in percent; 100 when nothing less is enough.
	/// - Parameters:
	///   - contrast: What the sign must have with whatever is seen through the key.
	///   - from: Never less than this.
	public func opacity(fill: Tone, sign: Tone, contrast: Double, from least: Int) -> Int {
		(least..<max(least, 100)).first { percent in
			[low, high].allSatisfy { sign.contrast(with: fill.veiling($0, percent)) >= contrast }
		} ?? 100
	}

	/// The same for all the signs a part may hold.
	public func opacity(fill: Tone, _ signs: [Tone], from least: Int) -> Int {
		signs.reduce(least) { least, sign in
			// A sign in color is made for the contrast of signs: it would never reach that of a text.
			let contrast = sign.contrast(with: fill) >= Palette.textContrast ? Palette.textContrast : Palette.signContrast
			return opacity(fill: fill, sign: sign, contrast: contrast, from: least)
		}
	}
}
