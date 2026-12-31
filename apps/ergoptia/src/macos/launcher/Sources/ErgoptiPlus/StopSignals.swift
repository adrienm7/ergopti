// apps/ergoptia/src/macos/launcher/Sources/ErgoptiPlus/StopSignals.swift

// ==============================================================================
// MODULE: Stop Signals
// DESCRIPTION:
// Turns the signals that ask a headless role to stop into one call, from the
// instant they lose their default effect. Another thread registers a listener, so
// a signal ignored first and listened to later would be lost in between: until
// each listener is there, a recorder keeps what came.
// ==============================================================================

import CPOSIXCompatibility
import Darwin
import Dispatch

/// Listens to these signals until the returned sources are canceled.
/// - Parameters:
///   - numbers: Signals that ask this process to stop.
///   - queue: Queue the listeners call on; it must not be blocked by the caller.
///   - stop: Called at least once when one came; it may be called again and from another thread.
/// - Returns: The listeners, which the caller keeps and cancels.
func listenForStopSignals(
	_ numbers: [Int32],
	on queue: DispatchQueue,
	_ stop: @escaping @Sendable () -> Void
) -> [DispatchSourceSignal] {
	// All of them first: a role that already holds something must not be ended by the second.
	let refused = numbers.filter { ergopti_early_signal_record($0) != 0 }
	let sources = numbers.map { number -> DispatchSourceSignal in
		let registered = DispatchSemaphore(value: 0)
		let source = DispatchSource.makeSignalSource(signal: number, queue: queue)
		source.setRegistrationHandler { registered.signal() }
		source.setEventHandler(handler: stop)
		source.resume()
		registered.wait()
		return source
	}
	// A signal this process cannot follow must not leave it deaf: it stops at once.
	let came = numbers.filter { ergopti_early_signal_settle($0) != 0 }
	if !refused.isEmpty || !came.isEmpty { stop() }
	return sources
}
