// Sources/ErgoptiPlus/PrivacyAccessWorker.swift

// ==============================================================================
// MODULE: Privacy Access Worker
// DESCRIPTION:
// Reads and requests the macOS privacy grants the permissions assistant guides
// (Input Monitoring, Screen Recording, Accessibility) from a fresh launcher
// process, so every poll sees the current TCC state.
//
// FEATURES & RATIONALE:
// 1. Fresh reads: CGPreflightScreenCaptureAccess answers from a value cached
//    for the life of a process, so the running runtime keeps reading a refusal
//    after the user turned the switch on. A short-lived role reads it anew on
//    every poll; the assistant then offers the restart the runtime needs.
// 2. Status never prompts: `status` calls only IOHIDCheckAccess,
//    CGPreflightScreenCaptureAccess and AXIsProcessTrusted (ledger L32), as the
//    Input Monitoring reader does. `request` is the one path that asks macOS
//    for its prompt, and only the assistant's Allow button reaches it.
// 3. Closed answers: one line, granted, denied or unknown; exit 64 on any
//    other argument list.
// ==============================================================================

import ApplicationServices
import CoreGraphics
import Foundation
import IOKit.hid

/// The grants this role reads, named as the assistant's adapter names them.
enum PrivacyService: String, CaseIterable {
	case listenEvent = "listen_event"
	case screenCapture = "screen_capture"
	case accessibility
}

/// The native calls of the role, injectable for tests.
struct PrivacyAccessCalls {
	var checkListenEvent: () -> IOHIDAccessType
	var requestListenEvent: () -> Bool
	var preflightScreenCapture: () -> Bool
	var requestScreenCapture: () -> Bool
	var accessibilityTrusted: (_ prompt: Bool) -> Bool

	static let system = PrivacyAccessCalls(
		checkListenEvent: { IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) },
		requestListenEvent: { IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) },
		preflightScreenCapture: { CGPreflightScreenCaptureAccess() },
		requestScreenCapture: { CGRequestScreenCaptureAccess() },
		accessibilityTrusted: { prompt in
			let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
			return AXIsProcessTrustedWithOptions([key: prompt] as CFDictionary)
		}
	)
}

/// Headless role, dispatched before the interactive application boots.
enum PrivacyAccessWorker {
	static let flag = "--privacy-access"

	static func handles(arguments: [String]) -> Bool {
		arguments.count > 1 && arguments[1] == flag
	}

	/// The current state of one grant, without prompting.
	static func status(_ service: PrivacyService, calls: PrivacyAccessCalls) -> InputMonitoringAccess {
		switch service {
		case .listenEvent: return inputMonitoringAccess(from: calls.checkListenEvent())
		case .screenCapture: return calls.preflightScreenCapture() ? .granted : .denied
		case .accessibility: return calls.accessibilityTrusted(false) ? .granted : .denied
		}
	}

	/// Asks macOS for its prompt, then answers the state it leaves.
	static func request(_ service: PrivacyService, calls: PrivacyAccessCalls) -> InputMonitoringAccess {
		switch service {
		case .listenEvent: return calls.requestListenEvent() ? .granted : status(service, calls: calls)
		case .screenCapture: return calls.requestScreenCapture() ? .granted : .denied
		case .accessibility: return calls.accessibilityTrusted(true) ? .granted : .denied
		}
	}

	/// `--privacy-access status|request <service>`: prints granted, denied or unknown.
	static func run(arguments: [String], calls: PrivacyAccessCalls = .system,
		output: (String) -> Void = { print($0) }) -> Int32 {
		guard arguments.count == 4, let service = PrivacyService(rawValue: arguments[3]) else { return 64 }
		switch arguments[2] {
		case "status": output(status(service, calls: calls).rawValue)
		case "request": output(request(service, calls: calls).rawValue)
		default: return 64
		}
		return 0
	}
}
