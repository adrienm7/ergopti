// packages/features/dictionary/src/ios/engine/WordFile.swift

#if canImport(Darwin)
	import Darwin
#else
	import Glibc
#endif

/// Read-only bytes, mapped from a file or held in memory. The system counts a
/// mapped file against no process and takes its pages back when it needs them,
/// which is what lets a keyboard extension carry whole dictionaries.
public final class WordFile: @unchecked Sendable {
	/// The bytes, valid as long as this object lives. Nothing writes to them, so threads may share it.
	let bytes: UnsafeRawBufferPointer
	private let isMapped: Bool

	/// Maps a file.
	public init(path: String) throws {
		let descriptor = open(path, O_RDONLY)
		guard descriptor >= 0 else { throw WordDataError("\(path): cannot be opened (\(errno))") }
		defer { close(descriptor) }
		var status = stat()
		guard fstat(descriptor, &status) == 0, status.st_size > 0 else {
			throw WordDataError("\(path): empty or unreadable (\(errno))")
		}
		let size = Int(status.st_size)
		guard let start = mmap(nil, size, PROT_READ, MAP_PRIVATE, descriptor, 0), start != MAP_FAILED else {
			throw WordDataError("\(path): cannot be mapped (\(errno))")
		}
		bytes = UnsafeRawBufferPointer(start: start, count: size)
		isMapped = true
	}

	/// Holds a copy of bytes made in memory.
	public init(_ content: [UInt8]) {
		let copy = UnsafeMutableRawBufferPointer.allocate(byteCount: content.count, alignment: MemoryLayout<Int32>.alignment)
		copy.copyBytes(from: content)
		bytes = UnsafeRawBufferPointer(copy)
		isMapped = false
	}

	deinit {
		if isMapped {
			munmap(UnsafeMutableRawPointer(mutating: bytes.baseAddress!), bytes.count)
		} else {
			bytes.deallocate()
		}
	}
}
