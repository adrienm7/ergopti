// tools/mutation/swift/MutationSwitch.swift
//
// The switch of the woven mutants: which one is on, and, in a coverage run, which
// parts ran. It is a file beside the program, because the launcher starts its
// own workers with an environment it cleans.

import Glibc

private struct MutationState: @unchecked Sendable {
	let active: Int
	let reached: String?
	let seen: UnsafeMutablePointer<Bool>
	static let sites = 1 << 20

	init() {
		seen = .allocate(capacity: Self.sites)
		seen.initialize(repeating: false, count: Self.sites)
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
			reached = access(folder + "/mutation-reached", F_OK) == 0 ? folder + "/mutation-reached" : nil
			return
		}
		active = 0
		reached = nil
	}
}

private let mutationState = MutationState()

private func recordReached(_ site: Int, in path: String) {
	if mutationState.seen[site] { return }
	mutationState.seen[site] = true
	let descriptor = open(path, O_WRONLY | O_APPEND | O_CLOEXEC)
	if descriptor >= 0 {
		var line = Array("\(site)\n".utf8)
		_ = write(descriptor, &line, line.count)
		close(descriptor)
	}
}

func ergoptiMutant(_ site: Int, _ mutant: Int) -> Bool {
	// The code around may read the error of its own last call after this one.
	let saved = errno
	defer { errno = saved }
	if let path = mutationState.reached { recordReached(site, in: path) }
	return mutationState.active == mutant
}
