// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/GuardianRegistrationJournalTests.swift

// ==============================================================================
// MODULE: Guardian Registration Journal Tests
// DESCRIPTION:
// A user whose remapping does not start sends a log: these lines are all it says
// about the guardian. Each way the registration can end must write what macOS
// answered and what was tried next.
// ==============================================================================

import Foundation
import ServiceManagement
import XCTest
@testable import ErgoptiPlus

/// Background Items as macOS might answer, one step after the other.
private final class AnsweringService: RemapGuardianModernService {
	var status: SMAppService.Status
	private let afterRegister: SMAppService.Status, afterRemoval: SMAppService.Status
	private let registerError: Error?, removalError: Error?
	init(_ status: SMAppService.Status, afterRegister: SMAppService.Status = .enabled, afterRemoval: SMAppService.Status = .notRegistered,
		registerError: Error? = nil, removalError: Error? = nil) {
		self.status = status; self.afterRegister = afterRegister; self.afterRemoval = afterRemoval
		self.registerError = registerError; self.removalError = removalError
	}
	func register() throws { status = afterRegister; if let registerError { throw registerError } }
	func unregister() throws { if let removalError { throw removalError }; status = afterRemoval }
}

final class GuardianRegistrationJournalTests: XCTestCase {
	private let refused = NSError(domain: "Refusal", code: 7)
	private let unsigned = NSError(domain: kRemapGuardianServiceErrorDomain, code: Int(kSMErrorInvalidSignature))

	private func journal(_ service: AnsweringService, healthy: Bool = true, legacy: Bool = true, developer: Bool = false)
		-> (RemapGuardianRegistrationStatus, [String]) {
		var lines: [String] = []
		let status = resolveModernRemapGuardianRegistration(service: service, guardianHealth: { healthy },
			legacyInvalidSignatureFallback: { legacy }, developerBuild: developer, report: { lines.append($0) })
		return (status, lines)
	}
	private func assertJournal(_ got: (RemapGuardianRegistrationStatus, [String]), _ status: RemapGuardianRegistrationStatus, _ lines: [String],
		line: UInt = #line) {
		XCTAssertEqual(got.0, status, line: line)
		XCTAssertEqual(got.1, lines, line: line)
	}
	private func found(_ status: String) -> String { "remap guardian Background Items status: " + status }

	func testASignedBuildWritesWhatMacOSAnswered() {
		let healthy = "remap guardian registered; guardian healthy: true", ill = "remap guardian registered; guardian healthy: false"
		assertJournal(journal(AnsweringService(.enabled)), .ready, [found("enabled")])
		assertJournal(journal(AnsweringService(.requiresApproval)), .requiresApproval, [found("requiresApproval")])
		assertJournal(journal(AnsweringService(.notRegistered)), .ready, [found("notRegistered"), healthy])
		assertJournal(journal(AnsweringService(.notFound), healthy: false), .unavailable, [found("notFound"), ill])
		assertJournal(journal(AnsweringService(.notRegistered, afterRegister: .requiresApproval)), .requiresApproval,
			[found("notRegistered"), "remap guardian registered; Login Items approval required"])
		assertJournal(journal(AnsweringService(.notRegistered, afterRegister: .notFound)), .unavailable,
			[found("notRegistered"), "remap guardian registration left status notFound"])
		assertJournal(journal(AnsweringService(.enabled), healthy: false), .unavailable,
			[found("enabled"), "stale remap guardian record removed; registering again", ill])
		assertJournal(journal(AnsweringService(.enabled, removalError: refused), healthy: false), .unavailable,
			[found("enabled"), "stale remap guardian record could not be removed: Refusal 7"])
		XCTAssertEqual(remapGuardianServiceStatusName(.enabled), "enabled")
	}

	func testARefusedRegistrationNamesItsErrorAndTheWayOut() {
		let first = found("notRegistered")
		assertJournal(journal(AnsweringService(.notRegistered, registerError: refused)), .ready,
			[first, "remap guardian registration refused: Refusal 7"])
		assertJournal(journal(AnsweringService(.notRegistered, afterRegister: .notRegistered, registerError: refused)), .unavailable,
			[first, "remap guardian registration refused: Refusal 7"])
		let error = "remap guardian registration refused: \(kRemapGuardianServiceErrorDomain) \(kSMErrorInvalidSignature)"
		assertJournal(journal(AnsweringService(.notRegistered, afterRegister: .notRegistered, registerError: unsigned)), .ready,
			[first, error, "remap guardian legacy LaunchAgent healthy"])
		let name = Identifiers.App.displayName
		assertJournal(journal(AnsweringService(.notRegistered, afterRegister: .notRegistered, registerError: unsigned), legacy: false), .unavailable,
			[first, error, "remap guardian legacy LaunchAgent not healthy; if launchctl reports last exit code 78, "
				+ "Background Task Management disallows it: allow \(name) in System Settings > "
				+ "General > Login Items & Extensions, then quit and reopen \(name)"])
	}

	func testADeveloperBuildSaysWhyItTookItsOwnAgent() {
		func last(_ service: AnsweringService, healthy: Bool = true, legacy: Bool = true) -> String? {
			let (status, lines) = journal(service, healthy: healthy, legacy: legacy, developer: true)
			XCTAssertEqual(status, legacy ? .ready : .unavailable)
			return lines.last
		}
		let ready = "; per-user legacy agent is ready"
		XCTAssertEqual(last(AnsweringService(.notRegistered), healthy: false), "developer build: registered guardian is not healthy" + ready)
		XCTAssertEqual(last(AnsweringService(.notRegistered, afterRegister: .notFound)),
			"developer build: registration left the agent unregistered" + ready)
		XCTAssertEqual(last(AnsweringService(.notRegistered, registerError: refused), healthy: false),
			"developer build: enabled guardian is not healthy" + ready)
		XCTAssertEqual(last(AnsweringService(.notRegistered, afterRegister: .notRegistered, registerError: refused)),
			"developer build: registration refused with Refusal 7" + ready)
		XCTAssertEqual(last(AnsweringService(.enabled, removalError: refused), healthy: false, legacy: false),
			"developer build: stale record could not be removed; per-user legacy agent is unavailable too")
	}

	func testAnUnsignedBuildWritesWhatHappenedToTheOldRecord() {
		func journal(_ service: AnsweringService, own: Bool = false, empty: Bool = true, healthy: Bool = true, exited: Bool = true, legacy: Bool = true)
			-> (RemapGuardianRegistrationOutcome, [String]) {
			var lines: [String] = []
			let outcome = resolveAdhocRemapGuardianRegistration(service: service, leasesAreEmpty: { empty }, guardianHealth: { healthy },
				guardianHasExited: { exited }, ownLegacyAgentLoaded: { own }, ensureLegacy: { legacy }, report: { lines.append($0) })
			return (outcome, lines)
		}
		let enabled = found("enabled"), never = "; the Background Items job is never registered"
		let ready = "ad hoc build: per-user legacy agent is ready" + never
		let cases: [((RemapGuardianRegistrationOutcome, [String]), RemapGuardianRegistrationStatus, RemapGuardianRegistrationNote, [String])] = [
			(journal(AnsweringService(.requiresApproval)), .requiresApproval, .adhocResetDeferred,
			 [found("requiresApproval"), "ad hoc build: Login Items approval is pending; the registration is not changed"]),
			(journal(AnsweringService(.notFound), legacy: false), .unavailable, .adhocLegacyOnly,
			 [found("notFound"), "ad hoc build: per-user legacy agent is unavailable" + never]),
			(journal(AnsweringService(.enabled), own: true), .ready, .adhocLegacyOnly,
			 [enabled, "ad hoc build: the enabled status is this app's own legacy agent; it is kept", ready]),
			(journal(AnsweringService(.enabled), empty: false), .ready, .adhocResetDeferred,
			 [enabled, "ad hoc build: lease records are live; the Background Items record is kept"]),
			(journal(AnsweringService(.enabled), empty: false, healthy: false), .ready, .adhocResetDeferred,
			 [enabled, "ad hoc build: lease records are live; the Background Items record is kept", ready]),
			(journal(AnsweringService(.enabled, removalError: refused)), .ready, .adhocResetRefused,
			 [enabled, "ad hoc build: the Background Items record could not be removed: Refusal 7", ready]),
			(journal(AnsweringService(.enabled, afterRemoval: .enabled)), .ready, .adhocResetRefused,
			 [enabled, "ad hoc build: Background Items still holds the agent after its removal", ready]),
			(journal(AnsweringService(.enabled), exited: false), .ready, .adhocResetRefused,
			 [enabled, "ad hoc build: the removed Background Items job did not exit", ready]),
			(journal(AnsweringService(.enabled, afterRemoval: .notFound)), .ready, .adhocLegacyOnly,
			 [enabled, "ad hoc build: the Background Items record an earlier build left was removed", ready]),
		]
		for (index, (got, status, note, lines)) in cases.enumerated() {
			XCTAssertEqual(got.0, RemapGuardianRegistrationOutcome(status: status, note: note), "case \(index)")
			XCTAssertEqual(got.1, lines, "case \(index)")
		}
	}

	func testTheAnswersReadByTheEngineKeepTheirWords() {
		XCTAssertEqual(RemapGuardianRegistrationOutcome(status: .ready, note: .adhocResetRefused).output, "ready\ndeveloper_adhoc_reset_refused\n")
		XCTAssertEqual(RemapGuardianRegistrationOutcome(status: .unavailable, note: nil).output, "unavailable\n")
		XCTAssertEqual([RemapGuardianRegistrationStatus.requiresApproval, .notRequested].map(\.rawValue), ["requires_approval", "not_requested"])
		XCTAssertEqual([RemapGuardianRegistrationNote.adhocLegacyOnly, .adhocResetDeferred].map(\.rawValue),
			["developer_adhoc_legacy_only", "developer_adhoc_reset_deferred"])
		XCTAssertEqual([RemapGuardianSettingsResult.opened, .notRequired].map(\.rawValue), ["opened", "not_required"])
		XCTAssertEqual([RemapGuardianUnregistrationResult.unregistered, .refused].map(\.rawValue), ["unregistered", "refused"])
	}
}
