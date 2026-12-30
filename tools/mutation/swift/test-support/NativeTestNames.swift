// tools/mutation/swift/test-support/NativeTestNames.swift
//
// Compiled into the scratch test target: macOS spellings only the tests use.

import Darwin
import Foundation
import XCTest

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

/// The launcher's module gives these two names as well (module/NativeFieldNames.swift). Swift 6.1
/// misses them in some batches of the test target, by the number of its files: it needs its own.
extension stat {
	var st_mtimespec: timespec { get { st_mtim } set { st_mtim = newValue } }
	var st_ctimespec: timespec { get { st_ctim } set { st_ctim = newValue } }
}

/// On a Mac every test class is an NSObject, whose own bind hides the one of the sockets inside its
/// methods: Apple's compiler refuses a bare bind there. With these two, the compiler here does too.
extension NSObject { func bind(_ binding: String, to observable: Any, withKeyPath keyPath: String, options: [String: Any]?) {} }
extension XCTestCase { func bind(_ binding: String, to observable: Any, withKeyPath keyPath: String, options: [String: Any]?) {} }
