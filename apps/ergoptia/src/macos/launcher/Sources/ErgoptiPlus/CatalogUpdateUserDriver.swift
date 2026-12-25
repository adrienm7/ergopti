// apps/ergoptia/src/macos/launcher/Sources/ErgoptiPlus/CatalogUpdateUserDriver.swift
//
// Sparkle user driver that speaks the shared locale catalog. It replaces
// Sparkle's standard interface, whose English windows cannot follow the
// driver's language, and whose modal alerts stall the launcher's main queue.
// A found update is only offered: Sparkle downloads it after the user picks
// Install, and every other answer (Later, Skip, closing the window) leaves it
// on the server. Once Install is picked, closing the download window only
// hides it: the update goes on and its next step shows again, as on Windows
// and Linux; only Cancel stops it (UPD-05, decided by the agent on
// 2026-11-21, to review by the maintainer). Install is the user's only choice:
// once the update is downloaded and staged, it is installed and the app
// relaunched at once, with no second « Install and relaunch » / « Install on
// quit » prompt (maintainer report 2026-12-18). There is no background
// install to keep consistent with: Sparkle never checks or downloads on its own
// (UpdateConsentPolicy), every session is the Lua driver's handoff of a release
// the user chose to install. A check the menu sent for one release the user
// already chose (« Mettre à jour vers vX », or the check window's Update)
// installs exactly that version with no « Installer / Plus tard » prompt:
// the click was the decision (field report 2026-12-20). Any other version
// Sparkle finds is offered as usual, and the log says why. Each reply is answered once; dismissUpdateInstallation drops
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

/// What the driver does with a found update.
enum UpdateFoundDecision: Equatable {
	/// The user already chose this release: install it with no prompt.
	case install
	/// Offer it; reason says why a consent did not apply, nil when none was given.
	case prompt(reason: String?)
}

/// Decides whether a found update was already chosen by the user.
enum UpdateInstallConsent {
	/// - Parameters:
	///   - consentedVersion: Short version the menu's install command named,
	///     nil for a plain check.
	///   - offeredVersion: Short version of the appcast item Sparkle found.
	///   - informationOnly: The item has nothing to install.
	static func decide(consentedVersion: String?, offeredVersion: String,
					   informationOnly: Bool) -> UpdateFoundDecision {
		guard let consented = consentedVersion else { return .prompt(reason: nil) }
		if informationOnly {
			return .prompt(reason: "the found release \(offeredVersion) is information only")
		}
		if consented != offeredVersion {
			return .prompt(reason: "Sparkle found \(offeredVersion), not the chosen \(consented)")
		}
		return .install
	}
}

/// Bytes of the running download, as Sparkle reports them.
struct UpdateDownloadProgress {
	/// Announced length; zero until the server gives one.
	var expectedBytes: UInt64 = 0
	var receivedBytes: UInt64 = 0

	/// Share received, at most the whole, or nil while the length is unknown.
	var fraction: Double? {
		expectedBytes > 0 ? min(1.0, Double(receivedBytes) / Double(expectedBytes)) : nil
	}
}

final class CatalogUpdateUserDriver: NSObject, SPUUserDriver, UpdateInstallConsenting {
	private let textsProvider: () -> UpdatePromptTexts?
	private let presenter: UpdatePromptPresenting
	private let currentVersion: () -> String
	private let log: (String) -> Void
	private var pendingUpdateReply: ((SPUUserUpdateChoice) -> Void)?
	private var pendingAcknowledgement: (() -> Void)?
	private var cancellation: (() -> Void)?
	private var download = UpdateDownloadProgress()
	/// The user closed the download window: the download goes on unseen.
	private var downloadHidden = false
	/// Release the user chose for the running check; consumed by its answer.
	private var consentedVersion: String?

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

	// MARK: - UpdateInstallConsenting

	/// Set by the command router before each check it starts.
	func consentToInstall(version: String?) {
		consentedVersion = version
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
		// The consent belongs to this check alone: a later check asks again.
		let consent = consentedVersion
		consentedVersion = nil
		// A staged update was already chosen: install and relaunch now, as
		// showReady does, instead of asking again (maintainer report 2026-12-18)
		if stage == .installing && !informationOnly {
			log("update \(version) already staged: installing and relaunching as chosen")
			reply(.install)
			return
		}
		switch UpdateInstallConsent.decide(consentedVersion: consent, offeredVersion: version,
										   informationOnly: informationOnly) {
		case .install:
			log("update \(version) installs as chosen in the menu, with no second prompt")
			reply(.install)
			return
		case .prompt(let reason):
			if let reason { log("update \(version) offered with a prompt: \(reason)") }
		}
		guard let texts = resolveTexts() else {
			reply(.dismiss)
			return
		}
		let offer = texts.updateFound(version: version, informationOnly: informationOnly)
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
		consentedVersion = nil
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
		consentedVersion = nil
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
		download = UpdateDownloadProgress()
		downloadHidden = false
		showDownloadProgress()
	}

	func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
		download = UpdateDownloadProgress(expectedBytes: expectedContentLength)
		showDownloadProgress()
	}

	func showDownloadDidReceiveData(ofLength length: UInt64) {
		download.receivedBytes += length
		showDownloadProgress()
	}

	private func showDownloadProgress() {
		guard !downloadHidden, let texts = resolveTexts() else { return }
		presenter.showProgress(texts.downloading(), fraction: download.fraction, onCancel: { [weak self] in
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

	/// The download the user asked for is staged: install it and relaunch now.
	/// The user already chose Install; asking « Install and relaunch » or
	/// « Install on quit » again was a second confirmation of the same choice
	/// (maintainer report 2026-12-18). The installing window replaces the
	/// download one while Sparkle quits the app to install.
	func showReady(toInstallAndRelaunch reply: @escaping @Sendable (SPUUserUpdateChoice) -> Void) {
		cancellation = nil
		downloadHidden = false
		log("update staged: installing and relaunching as the user chose")
		showInstallProgress(fraction: nil)
		reply(.install)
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
		consentedVersion = nil
		pendingUpdateReply = nil
		pendingAcknowledgement = nil
		cancellation = nil
		downloadHidden = false
		presenter.closeAll()
	}
}
