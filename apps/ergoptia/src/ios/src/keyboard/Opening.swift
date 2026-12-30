// apps/ergoptia/src/ios/src/keyboard/Opening.swift

import Darwin
import Foundation

/// How long one opening of the keyboard takes, until its keys are drawn, in the log where Pace writes. The first one counts
/// from the moment iOS started the process, which the user waits for too; the others from the controller iOS made.
@MainActor
struct Opening {
	#if DEBUG || MEASURED
		private static var isFirst = true
		private let made = ProcessInfo.processInfo.systemUptime
	#endif

	/// - Parameter ground: What is behind the keys, which every figure of the log up to the next opening goes with.
	func log(over ground: String) {
		#if DEBUG || MEASURED
			let isFirst = Opening.isFirst
			Opening.isFirst = false
			let seconds = isFirst ? Opening.sinceTheProcess() : ProcessInfo.processInfo.systemUptime - made
			guard let seconds else { return Store.log.error("opening not measured: \(errno)") }
			let which = isFirst ? "first" : "again"
			Store.log.notice("opening \(which, privacy: .public) over \(ground, privacy: .public): \(Int(seconds * 1000)) ms")
		#endif
	}

	#if DEBUG || MEASURED
		/// How long ago iOS started this process; nil when it does not say.
		private static func sinceTheProcess() -> Double? {
			var (info, size) = (kinfo_proc(), MemoryLayout<kinfo_proc>.stride)
			var asked = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
			guard sysctl(&asked, u_int(asked.count), &info, &size, nil, 0) == 0 else { return nil }
			let started = info.kp_proc.p_un.__p_starttime
			return Date().timeIntervalSince1970 - Double(started.tv_sec) - Double(started.tv_usec) / 1_000_000
		}
	#endif
}
