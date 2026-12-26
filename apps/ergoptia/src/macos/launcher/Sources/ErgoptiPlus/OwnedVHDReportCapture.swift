// Sources/ErgoptiPlus/OwnedVHDReportCapture.swift
import Darwin
import Foundation

/// What the downloaded helper wrote on one of its pipes, read without waiting and up to a limit.
struct OwnedVHDReportCapture {
	let reader: OwnedVHDReportDescriptor, maximum: Int
	private(set) var bytes = Data(), ended = false

	init(_ reader: OwnedVHDReportDescriptor, maximum: Int) { self.reader = reader; self.maximum = maximum }

	/// Reads once what is there now.
	/// - Returns: False when the pipe is not the original one, cannot be read or holds more than the limit.
	mutating func read() -> Bool {
		if ended { return true }
		guard reader.current() else { return false }
		var buffer = [UInt8](repeating: 0, count: 128)
		let count = Darwin.read(reader.number, &buffer, buffer.count), saved = errno
		guard reader.current() else { return false }
		if count == 0 { ended = true; return true }
		if count < 0 { return saved == EAGAIN || saved == EWOULDBLOCK || saved == EINTR }
		guard count <= maximum - bytes.count else { return false }
		bytes.append(contentsOf: buffer.prefix(count))
		return true
	}

	/// Reads the rest once the helper is gone: its last words, then the end of the pipe. One read gives only the
	/// first of the two, and a helper that answered and ended at once was refused.
	/// - Returns: Whether the end was read; an open pipe nobody writes any more has none.
	mutating func readToEnd() -> Bool {
		while !ended {
			let known = bytes.count
			guard read(), ended || bytes.count > known else { return false }
		}
		return true
	}
}
