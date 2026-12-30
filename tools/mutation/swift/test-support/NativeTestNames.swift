// tools/mutation/swift/test-support/NativeTestNames.swift
//
// Compiled into the scratch test target: macOS spellings only the tests use.

import Darwin

/// MacErrors.h
let paramErr = -50

/// The macOS spelling of the handler union, and the 32-bit microseconds of its timeval.
extension sigaction {
	struct HandlerUnion { var __sa_handler: __sighandler_t? }
	var __sigaction_u: HandlerUnion {
		get { HandlerUnion(__sa_handler: __sigaction_handler.sa_handler) }
		set { __sigaction_handler.sa_handler = newValue.__sa_handler }
	}
}
extension timeval { init(tv_sec: Int, tv_usec: Int32) { self.init(tv_sec: tv_sec, tv_usec: Int(tv_usec)) } }
