// static/ergopti_plus/macos/launcher/Tests/ErgoptiPlusTests/CatalogUpdateUserDriverTests.swift
//
// The in-app updater used Sparkle's standard interface: English windows, and
// the "has been downloaded, install it?" prompt the user reported. These tests
// pin the catalog-localized driver that replaced it: every locale carries every
// update text, a found update is only offered (Sparkle downloads after Install
// alone), and Sparkle's own English error text never reaches the user.

import AppKit
import Foundation
import Sparkle
import XCTest
@testable import ErgoptiPlus

@MainActor
final class CatalogUpdateUserDriverTests: XCTestCase {
	private final class RecordingPresenter: UpdatePromptPresenting {
		var prompts: [(prompt: UpdatePrompt, activate: Bool)] = []
		var choiceHandlers: [(Int?) -> Void] = []
		var progress: [UpdateProgressText] = []
		var cancelHandlers: [(() -> Void)?] = []
		var closeHandlers: [(() -> Void)?] = []
		var closeAllCount = 0
		var bringToFrontCount = 0

		func present(_ prompt: UpdatePrompt, activate: Bool, onChoice: @escaping (Int?) -> Void) {
			prompts.append((prompt, activate))
			choiceHandlers.append(onChoice)
		}

		func showProgress(_ text: UpdateProgressText, fraction: Double?,
						  onCancel: (() -> Void)?, onClose: (() -> Void)?) {
			progress.append(text)
			cancelHandlers.append(onCancel)
			closeHandlers.append(onClose)
		}

		func bringToFront() {
			bringToFrontCount += 1
		}

		func closeAll() {
			closeAllCount += 1
		}
	}

	/// {i18n}/data/locales, found from this file.
	private static let localesDirectory: String = {
		var url = URL(fileURLWithPath: #filePath)
		for _ in 0..<5 {
			url.deleteLastPathComponent()
		}
		return url.appendingPathComponent("_shared/core/i18n/data/locales").path
	}()

	private static func localization(_ code: String) throws -> LauncherLocalization {
		let loaded = try XCTUnwrap(LauncherLocalization.load(
			localesDirectory: localesDirectory,
			storedLocale: code,
			preferredLanguages: []))
		XCTAssertEqual(loaded.localeCode, code, "the \(code) catalog must load itself, not a fallback")
		return loaded
	}

	private static func localeCodes() throws -> [String] {
		let orderPath = URL(fileURLWithPath: localesDirectory)
			.deletingLastPathComponent()
			.appendingPathComponent("locale_order.json")
		let data = try Data(contentsOf: orderPath)
		let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
		return try XCTUnwrap(object["order"] as? [String])
	}

	private static func placeholders(_ text: String) -> Set<String> {
		let pattern = try! NSRegularExpression(pattern: "\\{[0-9]+\\}")
		let range = NSRange(text.startIndex..., in: text)
		return Set(pattern.matches(in: text, range: range).compactMap {
			Range($0.range, in: text).map { String(text[$0]) }
		})
	}

	private func makeDriver(
		_ code: String,
		presenter: RecordingPresenter
	) throws -> (CatalogUpdateUserDriver, LauncherLocalization) {
		let catalog = try Self.localization(code)
		let driver = CatalogUpdateUserDriver(
			textsProvider: { UpdatePromptTexts(localization: catalog) },
			presenter: presenter,
			currentVersion: { "0.0.0-dev.7" },
			log: { _ in })
		return (driver, catalog)
	}

	func testEveryLocaleCarriesEveryUpdateText() throws {
		let codes = try Self.localeCodes()
		XCTAssertEqual(codes.count, 21, "the update flow must speak every supported language")
		let english = try Self.localization("en")
		for code in codes {
			let catalog = try Self.localization(code)
			XCTAssertNotNil(UpdatePromptTexts(localization: catalog),
				"\(code) must define every update text, or the prompt could not be shown")
			for key in UpdatePromptTexts.requiredKeys {
				let text = try XCTUnwrap(catalog.text(key), "\(code) lacks \(key)")
				let reference = try XCTUnwrap(english.text(key))
				XCTAssertEqual(Self.placeholders(text), Self.placeholders(reference),
					"\(code) \(key) must keep the English placeholders")
			}
		}
	}

	func testFoundUpdateIsOfferedInTheUserLanguageAndDownloadsOnlyOnInstall() throws {
		let presenter = RecordingPresenter()
		let (driver, french) = try makeDriver("fr", presenter: presenter)
		var replies: [SPUUserUpdateChoice] = []

		driver.presentUpdateFound(
			version: "0.0.0-dev.140", stage: .notDownloaded,
			userInitiated: false, informationOnly: false) { replies.append($0) }

		let shown = try XCTUnwrap(presenter.prompts.first)
		XCTAssertEqual(shown.prompt.title, french.text("updater.available_window_title"))
		XCTAssertEqual(shown.prompt.message, french.text("updater.update_found_body", ["0.0.0-dev.140"]))
		XCTAssertEqual(shown.prompt.buttons, [
			try XCTUnwrap(french.text("updater.update_dialog_install")),
			try XCTUnwrap(french.text("updater.update_dialog_later")),
			try XCTUnwrap(french.text("updater.skip_version")),
		])
		XCTAssertFalse(shown.activate, "a scheduled check must not steal focus")
		XCTAssertTrue(replies.isEmpty, "nothing is downloaded before the user answers")

		presenter.choiceHandlers[0](0)
		presenter.choiceHandlers[0](0)
		XCTAssertEqual(replies, [.install], "Install answers once, and only Install downloads")
	}

	func testClosingOrLaterNeverDownloads() throws {
		let presenter = RecordingPresenter()
		let (driver, _) = try makeDriver("de", presenter: presenter)
		var replies: [SPUUserUpdateChoice] = []
		// Sparkle keeps one offer outstanding at a time: each is answered first.
		driver.presentUpdateFound(version: "2", stage: .notDownloaded, userInitiated: true, informationOnly: false) {
			replies.append($0)
		}
		presenter.choiceHandlers[0](nil)
		driver.presentUpdateFound(version: "2", stage: .notDownloaded, userInitiated: true, informationOnly: false) {
			replies.append($0)
		}
		presenter.choiceHandlers[1](1)
		XCTAssertEqual(replies, [.dismiss, .dismiss], "closing the window and Later both leave the update unfetched")
		XCTAssertTrue(presenter.prompts[0].activate, "a check the user asked for comes to the front")
	}

	/// Field report 2026-12-20 (v1.2.1-dev.7): « Mettre à jour vers vX » in
	/// the About menu opened Sparkle's « Installer / Plus tard / Ignorer »
	/// prompt. The menu click is the decision: the exact chosen version
	/// installs; anything else is still offered.
	func testInstallConsentAcceptsOnlyTheChosenVersion() {
		XCTAssertEqual(UpdateInstallConsent.decide(
			consentedVersion: "1.2.1-dev.7", offeredVersion: "1.2.1-dev.7", informationOnly: false), .install)
		XCTAssertEqual(UpdateInstallConsent.decide(
			consentedVersion: nil, offeredVersion: "1.2.1-dev.7", informationOnly: false), .prompt(reason: nil),
			"a plain check keeps its prompt")
		guard case .prompt(let other?) = UpdateInstallConsent.decide(
			consentedVersion: "1.2.1-dev.7", offeredVersion: "1.2.1-dev.8", informationOnly: false) else {
			XCTFail("another version than the chosen one must be offered, with a logged reason")
			return
		}
		XCTAssertTrue(other.contains("1.2.1-dev.8") && other.contains("1.2.1-dev.7"), other)
		guard case .prompt(let informational?) = UpdateInstallConsent.decide(
			consentedVersion: "1.2.1-dev.7", offeredVersion: "1.2.1-dev.7", informationOnly: true) else {
			XCTFail("an information-only item has nothing to install")
			return
		}
		XCTAssertFalse(informational.isEmpty)
	}

	func testChosenVersionInstallsWithoutAPromptOnceOnly() throws {
		let presenter = RecordingPresenter()
		let (driver, _) = try makeDriver("fr", presenter: presenter)
		var replies: [SPUUserUpdateChoice] = []

		driver.consentToInstall(version: "1.2.1-dev.7")
		driver.presentUpdateFound(version: "1.2.1-dev.7", stage: .notDownloaded, userInitiated: true,
								  informationOnly: false) { replies.append($0) }
		XCTAssertTrue(presenter.prompts.isEmpty, "the menu click was the decision: no second prompt")
		XCTAssertEqual(replies, [.install])

		// The consent belonged to that check: the next one asks again.
		driver.presentUpdateFound(version: "1.2.1-dev.7", stage: .notDownloaded, userInitiated: true,
								  informationOnly: false) { replies.append($0) }
		XCTAssertEqual(presenter.prompts.count, 1)
		XCTAssertEqual(replies, [.install])
	}

	func testAnotherVersionThanTheChosenOneIsOffered() throws {
		let presenter = RecordingPresenter()
		var logged: [String] = []
		let catalog = try Self.localization("fr")
		let driver = CatalogUpdateUserDriver(
			textsProvider: { UpdatePromptTexts(localization: catalog) },
			presenter: presenter,
			currentVersion: { "1.2.1-dev.6" },
			log: { logged.append($0) })
		var replies: [SPUUserUpdateChoice] = []

		driver.consentToInstall(version: "1.2.1-dev.7")
		driver.presentUpdateFound(version: "1.2.1-dev.8", stage: .notDownloaded, userInitiated: true,
								  informationOnly: false) { replies.append($0) }
		XCTAssertEqual(presenter.prompts.count, 1, "a release the user did not choose is offered")
		XCTAssertTrue(replies.isEmpty)
		XCTAssertTrue(logged.contains { $0.contains("1.2.1-dev.8") && $0.contains("1.2.1-dev.7") },
			"the log says why the prompt came back")
	}

	/// Maintainer report 2026-12-18: after Install, a second prompt still asked
	/// « Install and relaunch » or « Install on quit ». A staged update was
	/// already chosen: it installs and relaunches at once (install-without-reprompt).
	func testStagedUpdateInstallsWithoutAskingAgain() throws {
		let presenter = RecordingPresenter()
		let (driver, _) = try makeDriver("ja", presenter: presenter)
		var replies: [SPUUserUpdateChoice] = []
		driver.presentUpdateFound(version: "3", stage: .installing, userInitiated: true, informationOnly: false) {
			replies.append($0)
		}
		XCTAssertTrue(presenter.prompts.isEmpty, "install-without-reprompt: a staged update asks nothing")
		XCTAssertEqual(replies, [.install], "the staged update installs and relaunches")
	}

	/// The downloaded update installs and relaunches with no ready-to-install
	/// prompt; the installing window shows while Sparkle quits the app.
	func testReadyToInstallRelaunchesWithoutAPrompt() throws {
		let presenter = RecordingPresenter()
		let (driver, catalog) = try makeDriver("fr", presenter: presenter)
		let box = ChoiceBox()
		driver.showDownloadInitiated {}
		driver.showReady(toInstallAndRelaunch: { box.choices.append($0) })
		XCTAssertTrue(presenter.prompts.isEmpty, "install-without-reprompt: no « Install on quit » choice")
		XCTAssertEqual(box.choices, [.install], "the update installs and the app relaunches")
		let texts = try XCTUnwrap(UpdatePromptTexts(localization: catalog))
		XCTAssertEqual(presenter.progress.last, texts.installing(), "the installing window replaces the download")
		XCTAssertNil(presenter.progress.last?.cancelTitle, "installing cannot be cancelled")
	}

	/// The ready-to-install step needs no catalog: an unreadable one must not
	/// keep the chosen update waiting for the next quit.
	func testReadyToInstallInstallsEvenWithoutCatalog() {
		let presenter = RecordingPresenter()
		let driver = CatalogUpdateUserDriver(
			textsProvider: { nil }, presenter: presenter,
			currentVersion: { "1" }, log: { _ in })
		let box = ChoiceBox()
		driver.showReady(toInstallAndRelaunch: { box.choices.append($0) })
		XCTAssertEqual(box.choices, [.install])
		XCTAssertTrue(presenter.prompts.isEmpty)
	}

	/// Holds the choices a @Sendable reply records, which cannot mutate a local.
	private final class ChoiceBox: @unchecked Sendable {
		var choices: [SPUUserUpdateChoice] = []
	}

	func testDismissDropsPendingRepliesWithoutAnswering() throws {
		let presenter = RecordingPresenter()
		let (driver, _) = try makeDriver("en", presenter: presenter)
		var replies: [SPUUserUpdateChoice] = []
		driver.presentUpdateFound(version: "4", stage: .notDownloaded, userInitiated: true, informationOnly: false) {
			replies.append($0)
		}
		driver.dismissUpdateInstallation()
		presenter.choiceHandlers[0](0)
		XCTAssertEqual(presenter.closeAllCount, 1)
		XCTAssertTrue(replies.isEmpty, "a dismissed session must never be answered")
	}

	func testNoticesAreAcknowledgedOnlyWhenClosed() throws {
		let presenter = RecordingPresenter()
		let (driver, catalog) = try makeDriver("es", presenter: presenter)
		var acknowledgements = 0
		driver.showUpdateNotFoundWithError(NSError(domain: SUSparkleErrorDomain, code: Int(SUError.noUpdateError.rawValue))) {
			acknowledgements += 1
		}
		XCTAssertEqual(presenter.prompts[0].prompt.message,
			catalog.text("updater.install_error_no_macos_archive", ["0.0.0-dev.7"]))
		XCTAssertEqual(acknowledgements, 0,
			"acknowledging ends Sparkle's session, which would close the notice at once")
		presenter.choiceHandlers[0](nil)
		XCTAssertEqual(acknowledgements, 1)
	}

	/// v1.1.5 offered v1.1.6-dev.3, published with Windows files only; Install
	/// handed it to Sparkle, whose feed held nothing newer, and the user read
	/// the up-to-date notice (no-platform-file-install).
	func testAnInstallSparkleCannotFindIsAnErrorNotUpToDate() throws {
		let presenter = RecordingPresenter()
		let catalog = try Self.localization("fr")
		var lines: [String] = []
		let driver = CatalogUpdateUserDriver(
			textsProvider: { UpdatePromptTexts(localization: catalog) },
			presenter: presenter,
			currentVersion: { "1.1.5" },
			log: { lines.append($0) })
		// Reason 1 is SPUNoUpdateFoundReasonOnLatestVersion: the feed's newest item is the installed one
		let error = NSError(domain: SUSparkleErrorDomain, code: Int(SUError.noUpdateError.rawValue),
			userInfo: [SPUNoUpdateFoundReasonKey: NSNumber(value: 1)])
		driver.showUpdateNotFoundWithError(error) {}
		let shown = try XCTUnwrap(presenter.prompts.first).prompt
		XCTAssertEqual(shown.message, catalog.text("updater.install_error_no_macos_archive", ["1.1.5"]))
		XCTAssertNotEqual(shown.message, catalog.text("updater.up_to_date", ["1.1.5"]),
			"an install that found no macOS archive must never read as up to date")
		XCTAssertTrue(lines.contains { $0.hasPrefix("ERROR:") && $0.contains("no macOS archive") && $0.contains("reason 1") },
			"the refused install is logged as an error")
	}

	func testErrorsNeverShowSparkleText() throws {
		let presenter = RecordingPresenter()
		let (driver, catalog) = try makeDriver("fr", presenter: presenter)
		let cases: [(Int, String)] = [
			(Int(SUError.downloadError.rawValue), "updater.no_connection"),
			(Int(SUError.runningTranslocated.rawValue), "updater.move_to_applications"),
			(Int(SUError.signatureError.rawValue), "updater.install_error_signature"),
			(Int(SUError.unarchivingError.rawValue), "updater.install_error"),
		]
		for (index, entry) in cases.enumerated() {
			let error = NSError(domain: SUSparkleErrorDomain, code: entry.0,
				userInfo: [NSLocalizedDescriptionKey: "Sparkle English description"])
			driver.showUpdaterError(error) {}
			let shown = presenter.prompts[index].prompt
			XCTAssertEqual(shown.message, catalog.text(entry.1))
			XCTAssertFalse(shown.message.contains("Sparkle English"))
		}
	}

	func testExtractionReplacesTheCancellableDownloadWindow() throws {
		let presenter = RecordingPresenter()
		let (driver, _) = try makeDriver("en", presenter: presenter)
		driver.showDownloadInitiated {}
		XCTAssertNotNil(presenter.progress.last?.cancelTitle, "a download can be cancelled")
		let closesBefore = presenter.closeAllCount
		driver.showDownloadDidStartExtractingUpdate()
		XCTAssertEqual(presenter.closeAllCount, closesBefore + 1,
			"the download window and its Cancel button must go once cancelling is over")
		XCTAssertNil(presenter.progress.last?.cancelTitle, "installing cannot be cancelled")
	}

	/// UPD-05: closing the download window used to cancel the update, while
	/// Windows and Linux finish it without its window.
	func testClosingTheDownloadWindowKeepsTheUpdateGoing() throws {
		let presenter = RecordingPresenter()
		let (driver, _) = try makeDriver("en", presenter: presenter)
		var cancellations = 0
		driver.showDownloadInitiated { cancellations += 1 }
		driver.showDownloadDidReceiveExpectedContentLength(100)
		let close = try XCTUnwrap(presenter.closeHandlers.last ?? nil, "the download window reports its close box")
		close()
		XCTAssertEqual(cancellations, 0, "upd-05: closing the download window must not cancel the update")
		let shownBefore = presenter.progress.count
		driver.showDownloadDidReceiveData(ofLength: 40)
		XCTAssertEqual(presenter.progress.count, shownBefore, "a closed download window stays closed while it runs")
		driver.showUpdateInFocus()
		XCTAssertEqual(presenter.progress.count, shownBefore + 1, "asking for the update again shows its download")
		let cancel = try XCTUnwrap(presenter.cancelHandlers.last ?? nil, "the download keeps its Cancel button")
		cancel()
		XCTAssertEqual(cancellations, 1, "only Cancel stops the update")
	}

	func testClosingTheCheckingWindowCancelsTheCheck() throws {
		let presenter = RecordingPresenter()
		let (driver, _) = try makeDriver("en", presenter: presenter)
		var cancellations = 0
		driver.showUserInitiatedUpdateCheck { cancellations += 1 }
		let close = try XCTUnwrap(presenter.closeHandlers.last ?? nil)
		close()
		XCTAssertEqual(cancellations, 1, "nothing was consented yet: closing the check stops it")
	}

	func testUnreadableCatalogDismissesInsteadOfShowingEnglish() {
		let presenter = RecordingPresenter()
		let driver = CatalogUpdateUserDriver(
			textsProvider: { nil }, presenter: presenter,
			currentVersion: { "1" }, log: { _ in })
		var replies: [SPUUserUpdateChoice] = []
		driver.presentUpdateFound(version: "5", stage: .notDownloaded, userInitiated: true, informationOnly: false) {
			replies.append($0)
		}
		XCTAssertEqual(replies, [.dismiss])
		XCTAssertTrue(presenter.prompts.isEmpty)
	}

	/// Holds a value written by a @Sendable reply, which cannot mutate a local.
	private final class ResponseBox: @unchecked Sendable {
		var response: SUUpdatePermissionResponse?
	}

	func testPermissionAnswerNeverEnablesAutomaticDownloads() throws {
		let presenter = RecordingPresenter()
		let (driver, _) = try makeDriver("en", presenter: presenter)
		let box = ResponseBox()
		driver.show(SPUUpdatePermissionRequest(systemProfile: [])) { box.response = $0 }
		let response = try XCTUnwrap(box.response)
		XCTAssertTrue(response.automaticUpdateChecks)
		XCTAssertNotEqual(response.automaticUpdateDownloading?.boolValue, true)
	}

	/// Reads the source policy independently of the generated Swift composer.
	private static func nativeCaption(_ label: String) throws -> String {
		let manifestURL = URL(fileURLWithPath: localesDirectory)
			.deletingLastPathComponent().deletingLastPathComponent()
			.deletingLastPathComponent().deletingLastPathComponent()
			.appendingPathComponent("ui/apps.manifest.json")
		let data = try Data(contentsOf: manifestURL)
		let manifest = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
		// The policy also lists product_names, an array: read its two strings one by one.
		let policy = try XCTUnwrap(manifest["window_title"] as? [String: Any])
		let prefix = try XCTUnwrap(policy["prefix"] as? String)
		let separator = try XCTUnwrap(policy["separator"] as? String)
		return prefix.isEmpty ? label : prefix + separator + label
	}

	/// Finds the actual new native panel without adding a production test seam.
	private func newNativePanel(since previous: Set<ObjectIdentifier>) throws -> NSPanel {
		return try XCTUnwrap(NSApplication.shared.windows.first {
			$0 is NSPanel && !previous.contains(ObjectIdentifier($0))
		} as? NSPanel, "the updater must create a real native panel")
	}

	/// The stack of rows the panel's content view holds.
	private func contentStack(of panel: NSPanel) throws -> NSStackView {
		return try XCTUnwrap(panel.contentView?.subviews.compactMap { $0 as? NSStackView }.first,
			"the panel's content view holds its stack of rows")
	}

	/// Every row ends at least the panel margin before the window's right
	/// edge: the field report of 2026-11-24 showed the progress bar and the
	/// French button row touching it.
	private func assertMargins(of panel: NSPanel, _ label: String) throws {
		let content = try XCTUnwrap(panel.contentView)
		content.layoutSubtreeIfNeeded()
		let margin = UpdatePromptPanel.contentMargin
		let stack = try contentStack(of: panel)
		for row in stack.arrangedSubviews {
			// Auto Layout places a control by its alignment rectangle: a
			// button's bezel and a progress bar draw a few points beyond it,
			// so their frames would read as eating into the margin.
			let frame = stack.convert(row.alignmentRect(forFrame: row.frame), to: content)
			XCTAssertGreaterThanOrEqual(frame.minX, margin - 0.5, "\(label): a row starts inside the left margin")
			XCTAssertLessThanOrEqual(frame.maxX, content.bounds.width - margin + 0.5,
				"\(label): a row ends inside the right margin")
		}
	}

	func testEveryLocaleUsesBareUpdaterHeadingsAndSharedNativePanelCaptions() throws {
		_ = NSApplication.shared
		let presenter = UpdatePromptPanel()
		defer { presenter.closeAll() }
		var answers: [Int?] = []
		for code in try Self.localeCodes() {
			let catalog = try Self.localization(code)
			let texts = try XCTUnwrap(UpdatePromptTexts(localization: catalog))
			let offer = texts.updateFound(version: "2", informationOnly: false)
			let bareOffer = try XCTUnwrap(catalog.text("updater.available_window_title"))
			XCTAssertEqual(offer.prompt.title, bareOffer, "\(code) exposes a brandless heading")
			var previous = Set(NSApplication.shared.windows.map { ObjectIdentifier($0) })
			presenter.present(offer.prompt, activate: false) { answers.append($0) }
			let offerPanel = try newNativePanel(since: previous)
			XCTAssertEqual(offerPanel.title, try Self.nativeCaption(bareOffer), "\(code) native offer caption")
			let stack = try contentStack(of: offerPanel)
			try assertMargins(of: offerPanel, "\(code) offer")
			let heading = try XCTUnwrap(stack.arrangedSubviews.first as? NSTextField)
			XCTAssertEqual(heading.stringValue, bareOffer, "native chrome branding does not alter the heading")
			XCTAssertEqual(offerPanel.level, .normal, "an updater window must not be topmost")

			let progress = texts.checking()
			let bareProgress = try XCTUnwrap(catalog.text("updater.window_title"))
			XCTAssertEqual(progress.title, bareProgress)
			previous = Set(NSApplication.shared.windows.map { ObjectIdentifier($0) })
			presenter.showProgress(progress, fraction: nil, onCancel: {}, onClose: nil)
			let progressPanel = try newNativePanel(since: previous)
			XCTAssertEqual(progressPanel.title, try Self.nativeCaption(bareProgress), "\(code) native progress caption")
			try assertMargins(of: progressPanel, "\(code) progress")
			// The same window shows every later step: a message longer than the
			// first one ran past the right edge (field report, 2026-11-26).
			presenter.showProgress(texts.downloading(), fraction: 0.5, onCancel: {}, onClose: nil)
			try assertMargins(of: progressPanel, "\(code) downloading")
			presenter.showProgress(texts.installing(), fraction: nil, onCancel: nil, onClose: nil)
			try assertMargins(of: progressPanel, "\(code) installing")
			presenter.closeAll()
		}
		XCTAssertTrue(answers.isEmpty, "caption updates and programmatic closes never consent to a download")
	}

	func testReusedProgressPanelRetitlesWithoutReplacingItsOwner() throws {
		_ = NSApplication.shared
		let presenter = UpdatePromptPanel()
		defer { presenter.closeAll() }
		let previous = Set(NSApplication.shared.windows.map { ObjectIdentifier($0) })
		var cancellations = 0
		presenter.showProgress(UpdateProgressText(title: "Update", message: "Checking", cancelTitle: "Cancel"),
			fraction: nil, onCancel: { cancellations += 1 }, onClose: nil)
		let panel = try newNativePanel(since: previous)
		XCTAssertEqual(panel.title, try Self.nativeCaption("Update"))
		let stack = try contentStack(of: panel)
		let bar = try XCTUnwrap(stack.arrangedSubviews.compactMap { $0 as? NSProgressIndicator }.first)
		XCTAssertEqual(bar.accessibilityLabel(), "Checking", "the bar is named by its step (a11y-update-progress-label)")
		presenter.showProgress(UpdateProgressText(title: "Mise à jour", message: "Downloading", cancelTitle: "Cancel"),
			fraction: 0.5, onCancel: { cancellations += 1 }, onClose: nil)
		XCTAssertEqual(bar.accessibilityLabel(), "Downloading", "a reused bar follows its new step")
		XCTAssertTrue(NSApplication.shared.windows.contains { $0 === panel && $0.isVisible },
			"a progress refresh retains the same visible native panel")
		XCTAssertEqual(panel.title, try Self.nativeCaption("Mise à jour"), "a reused panel follows its new localized caption")
		XCTAssertEqual(cancellations, 0, "retitling must not invoke the cancellation action")
	}

	func testEscapeClosesThePromptAsItsCloseButtonDoes() throws {
		_ = NSApplication.shared
		let presenter = UpdatePromptPanel()
		defer { presenter.closeAll() }
		var choices: [Int?] = []
		let previous = Set(NSApplication.shared.windows.map { ObjectIdentifier($0) })
		presenter.present(UpdatePrompt(title: "t", message: "m", buttons: ["a", "b"]), activate: false) {
			choices.append($0)
		}
		let panel = try newNativePanel(since: previous)
		let escape = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
			timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: "\u{1b}",
			charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: UpdatePromptWindow.escapeKeyCode))
		panel.keyDown(with: escape)
		XCTAssertEqual(choices, [nil], "Escape answers once with the close button's « no choice », never a download")
		XCTAssertFalse(panel.isVisible, "Escape closes the prompt")
	}

	func testPanelOpensAndClosesWithoutReportingAChoice() {
		_ = NSApplication.shared
		let panel = UpdatePromptPanel()
		var choices: [Int?] = []
		panel.present(UpdatePrompt(title: "t", message: "m", buttons: ["a", "b"]), activate: false) {
			choices.append($0)
		}
		panel.showProgress(UpdateProgressText(title: "t", message: "p", cancelTitle: "c"), fraction: 0.5,
			onCancel: {}, onClose: nil)
		panel.showProgress(UpdateProgressText(title: "t", message: "q", cancelTitle: "c"), fraction: nil,
			onCancel: {}, onClose: nil)
		panel.bringToFront()
		panel.closeAll()
		panel.closeAll()
		XCTAssertTrue(choices.isEmpty, "replacing or closing a window programmatically reports no choice")
	}
}
