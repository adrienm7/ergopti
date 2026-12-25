// tools/mutation/swift/shims/NeedsMac/NeedsMac.swift
//
// MODULE: NeedsMac
// DESCRIPTION:
// The only body a shimmed native call may have when Linux holds no equivalent:
// stop the process with one marker line. A shim that returned a plausible value
// would answer for the code under test and turn a surviving mutant green, so a
// test that reaches this marker is recorded as "needs a Mac" and never scored.

import Glibc

/// Exit status of a test process that reached a native call without a Linux equivalent.
public let needsMacExitStatus: Int32 = 86

/// Ends the process, naming the native entry point on standard error.
public func needsMac(_ entry: String = #function) -> Never {
	fputs("needs-mac: \(entry)\n", stderr)
	fflush(stderr)
	_exit(needsMacExitStatus)
}
