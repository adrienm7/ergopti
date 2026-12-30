// tools/mutation/swift/MutationSwitch.swift
//
// The switch of the woven mutants: which one is on, and, in a coverage run, which
// parts ran. It is a file beside the program, because the launcher starts its
// own workers with an environment it cleans. What ran is one byte per part in a file
// mapped once: a test may close its input or use up its descriptors, and a file opened
// then would take the number the code around looks at, or miss what ran.

import Glibc

private struct MutationState: @unchecked Sendable {
	let active: Int
	let reached: UnsafeMutableBufferPointer<UInt8>?

	init() {
		var buffer = [CChar](repeating: 0, count: 4096)
		let length = readlink("/proc/self/exe", &buffer, 4095)
		var folder = length > 0 ? String(cString: buffer) : ""
		while let slash = folder.lastIndex(of: "/") {
			folder = String(folder[..<slash])
			let descriptor = open(folder + "/mutation-active", O_RDONLY | O_CLOEXEC)
			if descriptor < 0 { continue }
			var digits = [UInt8](repeating: 0, count: 32)
			let count = read(descriptor, &digits, 32)
			close(descriptor)
			active = digits.prefix(max(0, count)).reduce(0) { $1 >= 48 && $1 <= 57 ? $0 * 10 + Int($1) - 48 : $0 }
			reached = Self.map(folder + "/mutation-reached")
			return
		}
		active = 0
		reached = nil
	}

	/// The bytes of the parts, shared with every process of the run; nil outside a coverage run.
	private static func map(_ path: String) -> UnsafeMutableBufferPointer<UInt8>? {
		let descriptor = open(path, O_RDWR | O_CLOEXEC)
		if descriptor < 0 && errno == ENOENT { return nil }
		defer { close(descriptor) }
		var status = stat()
		guard descriptor >= 0, fstat(descriptor, &status) == 0,
			let start = mmap(nil, Int(status.st_size), PROT_READ | PROT_WRITE, MAP_SHARED, descriptor, 0), start != MAP_FAILED
		else { fatalError("the record of what ran cannot be mapped: \(errno)") }
		return UnsafeMutableBufferPointer(start: start.assumingMemoryBound(to: UInt8.self), count: Int(status.st_size))
	}
}

private let mutationState = MutationState()

func ergoptiMutant(_ site: Int, _ mutant: Int) -> Bool {
	// The code around may read the error of its own last call after this one.
	let saved = errno
	defer { errno = saved }
	if let parts = mutationState.reached {
		precondition(site < parts.count, "the record of what ran is too short")
		parts[site] = 1
	}
	return mutationState.active == mutant
}
