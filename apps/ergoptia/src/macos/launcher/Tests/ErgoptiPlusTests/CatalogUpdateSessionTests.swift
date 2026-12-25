// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/CatalogUpdateSessionTests.swift

// ==============================================================================
// MODULE: Update Session Tests
// DESCRIPTION:
// Follows one Sparkle session through the catalog driver: the fraction each
// window shows, the callbacks a finished step must no longer reach, and the log
// line of every decision. What a window says belongs to
// CatalogUpdateUserDriverTests.
// ==============================================================================

import Foundation
import Sparkle
import XCTest
@testable import ErgoptiPlus

@MainActor
final class CatalogUpdateSessionTests: XCTestCase {
	/// What the driver asked the windows for, in order.
	private enum Shown: Equatable {
		case prompt(String, activate: Bool)
		case progress(String, Double?)
		case front
		case closed
	}

	private final class Windows: UpdatePromptPresenting {
		var shown: [Shown] = []
		var choose: (Int?) -> Void = { _ in }
		var cancel: (() -> Void)?
		var close: (() -> Void)?

		func present(_ prompt: UpdatePrompt, activate: Bool, onChoice: @escaping (Int?) -> Void) {
			shown.append(.prompt(prompt.message, activate: activate))
			choose = onChoice
		}

		func showProgress(_ text: UpdateProgressText, fraction: Double?,
						  onCancel: (() -> Void)?, onClose: (() -> Void)?) {
			shown.append(.progress(text.message, fraction))
			(cancel, close) = (onCancel, onClose)
		}

		func bringToFront() { shown.append(.front) }
		func closeAll() { shown.append(.closed) }
	}

	/// Counts the calls Sparkle would receive.
	private final class Calls: @unchecked Sendable {
		var choices: [SPUUserUpdateChoice] = []
		var cancelled = 0
		var acknowledged = 0
	}

	private var windows = Windows()
	private var calls = Calls()
	private var lines: [String] = []
	private let checking = "menu.about.update_checking"
	private let downloading = "menu.about.update_downloading"
	private let installing = "menu.about.update_installing"
	private let failure = NSError(domain: "Some.Domain", code: 7)

	/// A driver whose texts are their own catalog keys, or that has no catalog.
	private func driver(readable: Bool = true) -> CatalogUpdateUserDriver {
		(windows, calls, lines) = (Windows(), Calls(), [])
		return CatalogUpdateUserDriver(
			textsProvider: { readable ? UpdatePromptTexts(lookup: { key, _ in key }) : nil },
			presenter: windows,
			currentVersion: { "1.0" },
			log: { self.lines.append($0) })
	}

	private func offer(_ driver: CatalogUpdateUserDriver, _ version: String = "2.0",
					   stage: SPUUserUpdateStage = .notDownloaded) {
		let calls = calls
		driver.presentUpdateFound(version: version, stage: stage, userInitiated: true,
								  informationOnly: false) { calls.choices.append($0) }
	}

	private func startDownload(_ driver: CatalogUpdateUserDriver) {
		let calls = calls
		driver.showDownloadInitiated { calls.cancelled += 1 }
	}

	// MARK: - Download progress

	func testTheDownloadShowsItsShareAndNeverMoreThanTheWhole() {
		let subject = driver()
		startDownload(subject)
		subject.showDownloadDidReceiveData(ofLength: 5)
		subject.showDownloadDidReceiveExpectedContentLength(200)
		subject.showDownloadDidReceiveData(ofLength: 50)
		subject.showDownloadDidReceiveData(ofLength: 100)
		subject.showDownloadDidReceiveData(ofLength: 250)
		XCTAssertEqual(windows.shown, [nil, nil, 0, 0.25, 0.75, 1].map { .progress(downloading, $0) })
	}

	func testAnUnknownLengthStaysIndeterminateAndASingleByteIsALength() {
		XCTAssertNil(UpdateDownloadProgress().fraction)
		XCTAssertNil(UpdateDownloadProgress(receivedBytes: 10).fraction)
		XCTAssertEqual(UpdateDownloadProgress(expectedBytes: 1).fraction, 0)
		XCTAssertEqual(UpdateDownloadProgress(expectedBytes: 1, receivedBytes: 1).fraction, 1)
	}

	func testASecondDownloadForgetsTheFirst() throws {
		let subject = driver()
		startDownload(subject)
		subject.showDownloadDidReceiveExpectedContentLength(100)
		try XCTUnwrap(windows.close)()
		windows.shown = []
		startDownload(subject)
		XCTAssertEqual(windows.shown, [.progress(downloading, nil)], "a new download shows, with no share yet")
	}

	// MARK: - Bringing the update to the front

	func testFocusShowsOnlyAHiddenDownload() throws {
		let subject = driver()
		subject.showUpdateInFocus()
		XCTAssertEqual(windows.shown, [.front], "there is no download to bring back")
		startDownload(subject)
		windows.shown = []
		subject.showUpdateInFocus()
		XCTAssertEqual(windows.shown, [.front], "a visible download is not drawn again")
		try XCTUnwrap(windows.close)()
		windows.shown = []
		subject.showUpdateInFocus()
		subject.showUpdateInFocus()
		XCTAssertEqual(windows.shown, [.progress(downloading, nil), .front, .front])
	}

	func testAHiddenDownloadThatEndedNeverComesBack() throws {
		let endings: [(String, (CatalogUpdateUserDriver) -> Void)] = [
			("extraction", { $0.showDownloadDidStartExtractingUpdate() }),
			("ready", { $0.showReady(toInstallAndRelaunch: { _ in }) }),
			("dismissed", { $0.dismissUpdateInstallation() }),
		]
		for (name, end) in endings {
			let subject = driver()
			startDownload(subject)
			try XCTUnwrap(windows.close)()
			end(subject)
			windows.shown = []
			subject.showUpdateInFocus()
			XCTAssertEqual(windows.shown, [.front], name)
		}
	}

	// MARK: - Installation

	func testInstallationShowsItsProgressWithoutAWayToCancel() {
		let subject = driver()
		startDownload(subject)
		windows.shown = []
		subject.showDownloadDidStartExtractingUpdate()
		subject.showExtractionReceivedProgress(0.4)
		subject.showInstallingUpdate(withApplicationTerminated: true, retryTerminatingApplication: {})
		XCTAssertEqual(windows.shown, [.closed, .progress(installing, nil), .progress(installing, 0.4),
									   .progress(installing, nil)])
		XCTAssertNil(windows.cancel)
		XCTAssertNil(windows.close)
	}

	func testTheRelaunchIsAcknowledgedAtOnce() {
		let calls = Calls()
		driver().showUpdateInstalledAndRelaunched(true) { calls.acknowledged += 1 }
		XCTAssertEqual(calls.acknowledged, 1)
	}

	// MARK: - Callbacks of a finished step

	/// Sparkle's cancellation is valid until its step ends: a later click on the
	/// same button must not call it.
	func testALateCancelReachesNoFinishedOperation() throws {
		let endings: [(String, (CatalogUpdateUserDriver) -> Void)] = [
			("found", { self.offer($0) }),
			("not found", { $0.showUpdateNotFoundWithError(self.failure) {} }),
			("error", { $0.showUpdaterError(self.failure) {} }),
			("extraction", { $0.showDownloadDidStartExtractingUpdate() }),
			("ready", { $0.showReady(toInstallAndRelaunch: { _ in }) }),
			("dismissed", { $0.dismissUpdateInstallation() }),
		]
		for (name, end) in endings {
			let subject = driver()
			startDownload(subject)
			let cancel = try XCTUnwrap(windows.cancel)
			end(subject)
			cancel()
			XCTAssertEqual(calls.cancelled, 0, name)
		}
	}

	func testCancellingTwiceCancelsOnce() throws {
		let subject = driver()
		startDownload(subject)
		let cancel = try XCTUnwrap(windows.cancel)
		cancel()
		cancel()
		XCTAssertEqual(calls.cancelled, 1)
	}

	func testANoticeIsAcknowledgedOnceAndNeverAfterADismissal() {
		let notices: [(CatalogUpdateUserDriver, Calls) -> Void] = [
			{ driver, calls in driver.showUpdateNotFoundWithError(self.failure) { calls.acknowledged += 1 } },
			{ driver, calls in driver.showUpdaterError(self.failure) { calls.acknowledged += 1 } },
		]
		for show in notices {
			let closed = driver()
			show(closed, calls)
			XCTAssertEqual(calls.acknowledged, 0, "the notice stays until the user closes it")
			windows.choose(0)
			windows.choose(nil)
			XCTAssertEqual(calls.acknowledged, 1)

			let dismissed = driver()
			show(dismissed, calls)
			dismissed.dismissUpdateInstallation()
			windows.choose(nil)
			XCTAssertEqual(calls.acknowledged, 0)
		}
	}

	func testAnUnreadableCatalogAcknowledgesANoticeItCannotShow() {
		let unreadable = "ERROR: update prompt skipped: the locale catalog is unreadable or incomplete"
		let missing = driver(readable: false)
		missing.showUpdateNotFoundWithError(failure) { [calls] in calls.acknowledged += 1 }
		XCTAssertEqual(calls.acknowledged, 1)
		XCTAssertEqual(lines.last, unreadable)
		let failed = driver(readable: false)
		failed.showUpdaterError(failure) { [calls] in calls.acknowledged += 1 }
		XCTAssertEqual(calls.acknowledged, 1)
		XCTAssertEqual(lines.last, unreadable)
		XCTAssertEqual(windows.shown, [])
	}

	// MARK: - Consent

	/// A consent answers the check it was given for, however that check ends.
	func testAConsentNeverOutlivesItsCheck() {
		let endings: [(String, (CatalogUpdateUserDriver) -> Void)] = [
			("not found", { $0.showUpdateNotFoundWithError(self.failure) {} }),
			("error", { $0.showUpdaterError(self.failure) {} }),
			("dismissed", { $0.dismissUpdateInstallation() }),
		]
		for (name, end) in endings {
			let subject = driver()
			subject.consentToInstall(version: "2.0")
			end(subject)
			offer(subject)
			XCTAssertEqual(calls.choices, [], "\(name): a later check asks again")
			XCTAssertEqual(windows.shown.last, .prompt("updater.update_found_body", activate: true), name)
		}
	}

	func testThePermissionAnswerSharesNoSystemProfile() {
		final class Answer: @unchecked Sendable { var sendsProfile: Bool? }
		let answer = Answer()
		driver().show(SPUUpdatePermissionRequest(systemProfile: [])) { answer.sendsProfile = $0.sendSystemProfile }
		XCTAssertEqual(answer.sendsProfile, false)
	}

	// MARK: - Notices and log

	func testNoticesTakeTheFrontAndACheckShowsNoShare() {
		let subject = driver()
		subject.showUserInitiatedUpdateCheck {}
		subject.showUpdateNotFoundWithError(failure) {}
		subject.showUpdaterError(failure) {}
		XCTAssertEqual(windows.shown, [
			.progress(checking, nil),
			.prompt("updater.install_error_no_macos_archive", activate: true),
			.prompt("updater.install_error", activate: true),
		])
	}

	func testEveryDecisionLeavesItsLine() {
		let subject = driver()
		offer(subject, stage: .installing)
		subject.consentToInstall(version: "2.0")
		offer(subject)
		subject.showReady(toInstallAndRelaunch: { _ in })
		subject.showUpdateNotFoundWithError(failure) {}
		subject.showUpdaterError(failure) {}
		subject.showUpdateReleaseNotesFailedToDownloadWithError(failure)
		XCTAssertEqual(calls.choices, [.install, .install])
		XCTAssertEqual(lines, [
			"update 2.0 already staged: installing and relaunching as chosen",
			"update 2.0 installs as chosen in the menu, with no second prompt",
			"update staged: installing and relaunching as the user chose",
			"ERROR: update install refused: the feed holds no macOS archive of the offered release "
				+ "(Some.Domain 7, reason -1, installed 1.0)",
			"ERROR: update failed: Some.Domain 7",
			"update release notes unavailable: Some.Domain 7",
		])
	}
}
