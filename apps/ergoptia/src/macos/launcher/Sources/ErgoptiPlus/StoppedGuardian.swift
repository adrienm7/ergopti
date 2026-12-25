// Sources/ErgoptiPlus/StoppedGuardian.swift
// What a bridge asks of the system about the guardian it started stopped, before that guardian may run.

import Darwin

/// The defaults are the system itself: only a test answers otherwise.
struct StoppedGuardianSystem {
	/// The program at this path now.
	var identity: (String) -> LeaseExecutableIdentity? = { LeaseExecutableIdentity.capture(at: $0) }
	var signal: (pid_t, Int32) -> Int32 = { Darwin.kill($0, $1) }
	/// Takes the last word of this child, when it has one.
	var wait: (pid_t) -> pid_t = { child in
		var status: Int32 = 0
		return waitpid(child, &status, WNOHANG)
	}
	/// Waits before the next look; false gives the child up, which the system never does.
	var pause: (useconds_t) -> Bool = { usleep($0); return true }
}
