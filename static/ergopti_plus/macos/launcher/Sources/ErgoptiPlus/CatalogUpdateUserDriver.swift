// static/ergopti_plus/macos/launcher/Sources/ErgoptiPlus/CatalogUpdateUserDriver.swift
//
// Sparkle user driver that speaks the shared locale catalog. It replaces
// Sparkle's standard interface, whose English windows cannot follow the
// driver's language, and whose modal alerts stall the launcher's main queue.
// A found update is only offered: Sparkle downloads it after the user picks
// Install, and every other answer (Later, Skip, closing the window) leaves it
// on the server. Once Install is picked, closing the download window only
// hides it: the update goes on and its next step shows again, as on Windows
// and Linux; only Cancel stops it (UPD-05, decided by the agent on
// 2026-11-21, to review by the maintainer). Each reply is answered once; dismissUpdateInstallation drops
// the pending ones without answering, as Sparkle requires. Sparkle's installer
// progress agent, shown after the launcher quits to install, is a separate
// process no user driver reaches (project memory:
// project-sparkle-installer-progress-is-outside-the-user-driver).

import AppKit
import Sparkle

/// Presents the update flow's windows. Every call happens on the main actor.
@MainActor
protocol UpdatePromptPresenting: AnyObject {
	/// Shows a prompt; onChoice receives the pressed button's index, or nil
	/// when the user closed the window. Replaces any prompt or progress window.
	func present(_ prompt: UpdatePrompt, activate: Bool, onChoice: @escaping (Int?) -> Void)
	/// Shows or updates the progress window; a nil fraction is indeterminate.
	/// onCancel runs on the Cancel button, onClose when the user closes the
	/// window with its close box; a nil onClose closes it with no effect.
	func showProgress(_ text: UpdateProgressText, fraction: Double?,
					  onCancel: (() -> Void)?, onClose: (() -> Void)?)
	/// Brings the current window to the front.
	func bringToFront()
	/// Closes every window without reporting a choice.
	func closeAll()
}

final class CatalogUpdateUserDriver: NSObject, SPUUserDriver {
	private let textsProvider: () -> UpdatePromptTexts?
	private let presenter: UpdatePromptPresenting
	private let currentVersion: () -> String
	private let log: (String) -> Void
	private var pendingUpdateReply: ((SPUUserUpdateChoice) -> Void)?
	private var pendingReadyReply: ((SPUUserUpdateChoice) -> Void)?
	private var pendingAcknowledgement: (() -> Void)?
	private var cancellation: (() -> Void)?
	private var expectedBytes: UInt64 = 0
	private var receivedBytes: UInt64 = 0
	/// The user closed the download window: the download goes on unseen.
	private var downloadHidden = false

	/// - Parameters:
	///   - textsProvider: Resolves the catalog for each window, so a language
	///     change applies to the next prompt; nil when the catalog is unreadable.
	///   - presenter: Owns the windows.
	///   - currentVersion: Version shown when the offered release has no macOS archive.
	///   - log: Launcher log sink.
	init(
		textsProvider: @escaping () -> UpdatePromptTexts?,
		presenter: UpdatePromptPresenting,
		currentVersion: @escaping () -> String,
		log: @escaping (String) -> Void
	) {
		self.textsProvider = textsProvider
		self.presenter = presenter
		self.currentVersion = currentVersion
		self.log = log
		super.init()
	}

	private func resolveTexts() -> UpdatePromptTexts? {
		guard let texts = textsProvider() else {
			log("ERROR: update prompt skipped: the locale catalog is unreadable or incomplete")
			return nil
		}
		return texts
	}

	private func answerUpdate(_ choice: SPUUserUpdateChoice) {
		let reply = pendingUpdateReply
		pendingUpdateReply = nil
		reply?(choice)
	}

	private func answerReady(_ choice: SPUUserUpdateChoice) {
		let reply = pendingReadyReply
		pendingReadyReply = nil
		reply?(choice)
	}

	private func acknowledge() {
		let acknowledgement = pendingAcknowledgement
		pendingAcknowledgement = nil
		acknowledgement?()
	}

	private func cancelOperation() {
		let cancel = cancellation
		cancellation = nil
		cancel?()
	}

	// MARK: - SPUUserDriver

	func show(_ request: SPUUpdatePermissionRequest,
			  reply: @escaping @Sendable (SUUpdatePermissionResponse) -> Void) {
		// Unreachable while Info.plist defines SUEnableAutomaticChecks. Never
		// answer with automatic downloads: checks only fetch the appcast.
		reply(SUUpdatePermissionResponse(automaticUpdateChecks: true, sendSystemProfile: false))
	}

	func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
		self.cancellation = cancellation
		guard let texts = resolveTexts() else { return }
		// Closing the checking window cancels the check: nothing was consented yet.
		let cancel: () -> Void = { [weak self] in self?.cancelOperation() }
		presenter.showProgress(texts.checking(), fraction: nil, onCancel: cancel, onClose: cancel)
	}

	func showUpdateFound(with appcastItem: SUAppcastItem,
						 state: SPUUserUpdateState,
						 reply: @escaping @Sendable (SPUUserUpdateChoice) -> Void) {
		presentUpdateFound(
			version: appcastItem.displayVersionString,
			stage: state.stage,
			userInitiated: state.userInitiated,
			informationOnly: appcastItem.isInformationOnlyUpdate,
			reply: reply)
	}

	/// Value-typed core of showUpdateFound (SUAppcastItem and
	/// SPUUserUpdateState have no public initializer).
	func presentUpdateFound(
		version: String,
		stage: SPUUserUpdateStage,
		userInitiated: Bool,
		informationOnly: Bool,
		reply: @escaping (SPUUserUpdateChoice) -> Void
	) {
		cancellation = nil
		guard let texts = resolveTexts() else {
			reply(.dismiss)
			return
		}
		let offer = texts.updateFound(version: version, stage: stage, informationOnly: informationOnly)
		pendingUpdateReply = reply
		// A scheduled check must not steal focus; a check the user asked for may.
		presenter.present(offer.prompt, activate: userInitiated) { [weak self] index in
			self?.answerUpdate(offer.choice(at: index))
		}
	}

	func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {
		// The appcast carries no release notes link: nothing to render.
	}

	func showUpdateReleaseNotesFailedToDownloadWithError(_ error: any Error) {
		let nsError = error as NSError
		log("update release notes unavailable: \(nsError.domain) \(nsError.code)")
	}

	/// Every Sparkle check is the Lua driver's handoff of a release it offered
	/// (the update window's Install, the About row, the notification), never a
	/// plain check: Lua answers "up to date" itself. A feed that holds no newer
	/// item for this Mac therefore means the offered release has no macOS
	/// archive, and saying "up to date" hid that failure behind a success
	/// (field report 2026-12-15, v1.1.5 offered v1.1.6-dev.3 with Windows files
	/// only).
	func showUpdateNotFoundWithError(_ error: any Error,
									 acknowledgement: @escaping () -> Void) {
		cancellation = nil
		let nsError = error as NSError
		let reason = (nsError.userInfo[SPUNoUpdateFoundReasonKey] as? NSNumber)?.intValue ?? -1
		log("ERROR: update install refused: the feed holds no macOS archive of the offered release "
			+ "(\(nsError.domain) \(nsError.code), reason \(reason), installed \(currentVersion()))")
		guard let texts = resolveTexts() else {
			acknowledgement()
			return
		}
		// Acknowledging ends Sparkle's session, which dismisses the installation
		// UI: answer only once the user closed the notice.
		pendingAcknowledgement = acknowledgement
		presenter.present(texts.noMacArchive(currentVersion: currentVersion()), activate: true) { [weak self] _ in
			self?.acknowledge()
		}
	}

	func showUpdaterError(_ error: any Error,
						  acknowledgement: @escaping () -> Void) {
		cancellation = nil
		let nsError = error as NSError
		log("ERROR: update failed: \(nsError.domain) \(nsError.code)")
		guard let texts = resolveTexts() else {
			acknowledgement()
			return
		}
		pendingAcknowledgement = acknowledgement
		presenter.present(texts.failure(domain: nsError.domain, code: nsError.code), activate: true) { [weak self] _ in
			self?.acknowledge()
		}
	}

	func showDownloadInitiated(cancellation: @escaping () -> Void) {
		self.cancellation = cancellation
		expectedBytes = 0
		receivedBytes = 0
		downloadHidden = false
		showDownloadProgress()
	}

	func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
		expectedBytes = expectedContentLength
		receivedBytes = 0
		showDownloadProgress()
	}

	func showDownloadDidReceiveData(ofLength length: UInt64) {
		receivedBytes += length
		showDownloadProgress()
	}

	private func showDownloadProgress() {
		guard !downloadHidden, let texts = resolveTexts() else { return }
		let fraction = expectedBytes > 0 ? min(1.0, Double(receivedBytes) / Double(expectedBytes)) : nil
		presenter.showProgress(texts.downloading(), fraction: fraction, onCancel: { [weak self] in
			self?.cancelOperation()
		}, onClose: { [weak self] in
			self?.downloadHidden = true
		})
	}

	func showDownloadDidStartExtractingUpdate() {
		// Cancelling is only valid until extraction starts: replace the download
		// window, whose Cancel button and close box would no longer cancel.
		cancellation = nil
		downloadHidden = false
		presenter.closeAll()
		showInstallProgress(fraction: nil)
	}

	func showExtractionReceivedProgress(_ progress: Double) {
		showInstallProgress(fraction: progress)
	}

	private func showInstallProgress(fraction: Double?) {
		guard let texts = resolveTexts() else { return }
		presenter.showProgress(texts.installing(), fraction: fraction, onCancel: nil, onClose: nil)
	}

	func showReady(toInstallAndRelaunch reply: @escaping @Sendable (SPUUserUpdateChoice) -> Void) {
		guard let texts = resolveTexts() else {
			// Dismiss keeps the staged update for the next quit.
			reply(.dismiss)
			return
		}
		let offer = texts.readyToInstall()
		pendingReadyReply = reply
		presenter.present(offer.prompt, activate: true) { [weak self] index in
			self?.answerReady(offer.choice(at: index))
		}
	}

	func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool,
							  retryTerminatingApplication: @escaping () -> Void) {
		showInstallProgress(fraction: nil)
	}

	func showUpdateInstalledAndRelaunched(_ relaunched: Bool,
										  acknowledgement: @escaping () -> Void) {
		acknowledgement()
	}

	func showUpdateInFocus() {
		// A hidden download comes back where it stands.
		if downloadHidden {
			downloadHidden = false
			showDownloadProgress()
		}
		presenter.bringToFront()
	}

	func dismissUpdateInstallation() {
		pendingUpdateReply = nil
		pendingReadyReply = nil
		pendingAcknowledgement = nil
		cancellation = nil
		downloadHidden = false
		presenter.closeAll()
	}
}
