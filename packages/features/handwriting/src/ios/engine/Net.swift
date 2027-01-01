// packages/features/handwriting/src/ios/engine/Net.swift

#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// A model this engine cannot read.
public struct ModelError: Error {
	public let reason: String
}

/// The network of Net.java: it says, for each frame of the ink, how likely each sign is.
struct Net {
	/// « EHW1 »: changes with the layers, so that a file of another version is refused.
	private static let format = Figures.Net.format
	private static let near = Figures.Net.near
	private static let wide = Figures.Net.wide

	/// Reads the numbers of the file one after the other.
	private struct File {
		let bytes: [UInt8]
		var at = 0

		mutating func take(_ count: Int) throws -> ArraySlice<UInt8> {
			guard count >= 0, at + count <= bytes.count else { throw ModelError(reason: "cut short") }
			defer { at += count }
			return bytes[at..<(at + count)]
		}

		mutating func int() throws -> Int {
			let bits = try take(4).reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
			return Int(Int32(bitPattern: bits))
		}

		mutating func floats(_ count: Int) throws -> [Float] {
			let part = Array(try take(4 * count))
			return (0..<count).map { i in
				Float(bitPattern: (0..<4).reduce(UInt32(0)) { $0 | UInt32(part[4 * i + $1]) << UInt32(8 * $1) })
			}
		}
	}

	/// One matrix of weights: what each input adds to each output, input after input, then what each output starts from.
	private struct Layer {
		let outputs: Int
		let weights: [Float]
		let start: [Float]

		init(_ file: inout File, _ inputs: Int, _ outputs: Int) throws {
			self.outputs = outputs
			let scales = try file.floats(outputs)
			start = try file.floats(outputs)
			var weights = [Float]()
			weights.reserveCapacity(inputs * outputs)
			for (i, byte) in try file.take(inputs * outputs).enumerated() {
				weights.append(Float(Int8(bitPattern: byte)) * scales[i % outputs])
			}
			self.weights = weights
		}

		/// Adds what `count` numbers give, those of the inputs from `first` on.
		func add(
			_ from: UnsafePointer<Float>, _ count: Int, first: Int = 0, to: UnsafeMutablePointer<Float>
		) {
			weights.withUnsafeBufferPointer { weights in
				for i in 0..<count {
					let v = from[i]
					if v == 0 { continue }
					let row = weights.baseAddress! + (first + i) * outputs
					for o in 0..<outputs { to[o] += v * row[o] }
				}
			}
		}
	}

	private struct Block {
		let step: Int
		let side: Layer
		let wider: Layer
		let back: Layer
	}

	/// The sign of each output, the first being none.
	let signs: [UInt16]
	private let width: Int
	private let first: Layer
	private let blocks: [Block]
	private let last: Layer

	init(_ bytes: [UInt8]) throws {
		var file = File(bytes: bytes)
		guard bytes.count >= 4, try file.int() == Int(Net.format) else { throw ModelError(reason: "another format") }
		guard try file.int() == Frames.numbers else { throw ModelError(reason: "made for other frames") }
		width = try file.int()
		var steps: [Int] = []
		for _ in 0..<(try file.int()) { steps.append(try file.int()) }
		let text = try file.take(try file.int())
		signs = [0] + Array(String(decoding: text, as: UTF8.self).utf16)
		first = try Layer(&file, Net.near * Frames.numbers, width)
		var blocks: [Block] = []
		for step in steps {
			blocks.append(Block(
				step: step, side: try Layer(&file, Net.wide, width), wider: try Layer(&file, width, 2 * width),
				back: try Layer(&file, 2 * width, width)))
		}
		self.blocks = blocks
		last = try Layer(&file, width, signs.count)
		guard file.at == bytes.count else { throw ModelError(reason: "more than its layers") }
	}

	/// For each frame, the logarithm of the share of each sign.
	func read(_ frames: Frames) -> [Float] {
		let n = frames.count
		var x = [Float](repeating: 0, count: n * width)
		frames.values.withUnsafeBufferPointer { values in
			x.withUnsafeMutableBufferPointer { x in
				for t in 0..<n {
					let to = x.baseAddress! + t * width
					Net.copy(first.start, to)
					for k in 0..<Net.near {
						let from = t + k - Net.near / 2
						if from < 0 || from >= n { continue }
						first.add(values.baseAddress! + from * Frames.numbers, Frames.numbers, first: k * Frames.numbers, to: to)
					}
					Net.positive(to, width)
				}
			}
		}
		for block in blocks { x = pass(x, n, block) }
		var r = [Float](repeating: 0, count: n * signs.count)
		x.withUnsafeBufferPointer { x in
			r.withUnsafeMutableBufferPointer { r in
				for t in 0..<n {
					let to = r.baseAddress! + t * signs.count
					Net.copy(last.start, to)
					last.add(x.baseAddress! + t * width, width, to: to)
					Net.share(to, signs.count)
				}
			}
		}
		return r
	}

	private func pass(_ x: [Float], _ n: Int, _ block: Block) -> [Float] {
		var next = x
		var side = [Float](repeating: 0, count: width)
		var wide = [Float](repeating: 0, count: 2 * width)
		x.withUnsafeBufferPointer { x in
			next.withUnsafeMutableBufferPointer { next in
				side.withUnsafeMutableBufferPointer { side in
					wide.withUnsafeMutableBufferPointer { wide in
						for t in 0..<n {
							Net.copy(block.side.start, side.baseAddress!)
							for k in 0..<Net.wide {
								let from = t + (k - Net.wide / 2) * block.step
								if from < 0 || from >= n { continue }
								for c in 0..<width { side[c] += block.side.weights[k * width + c] * x[from * width + c] }
							}
							Net.copy(block.wider.start, wide.baseAddress!)
							block.wider.add(side.baseAddress!, width, to: wide.baseAddress!)
							Net.positive(wide.baseAddress!, 2 * width)
							let to = next.baseAddress! + t * width
							for c in 0..<width { to[c] += block.back.start[c] }
							block.back.add(wide.baseAddress!, 2 * width, to: to)
						}
					}
				}
			}
		}
		return next
	}

	private static func copy(_ from: [Float], _ to: UnsafeMutablePointer<Float>) {
		for i in from.indices { to[i] = from[i] }
	}

	private static func positive(_ x: UnsafeMutablePointer<Float>, _ n: Int) {
		for i in 0..<n { x[i] = max(0, x[i]) }
	}

	/// Makes scores the logarithms of shares.
	private static func share(_ x: UnsafeMutablePointer<Float>, _ n: Int) {
		var most = x[0]
		for i in 0..<n { most = max(most, x[i]) }
		var sum = 0.0
		for i in 0..<n { sum += exp(Double(x[i] - most)) }
		let all = most + Float(log(sum))
		for i in 0..<n { x[i] -= all }
	}
}
