// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/UpdateDecisionTests.swift

// ==============================================================================
// MODULE: Update Decision Tests
// DESCRIPTION:
// The edges of what decides an update: a menu command read once and logged
// without its secret, the choice each button of an offer means, the text an
// error leads to, and why Sparkle must not start.
// ==============================================================================

import Foundation
import Security
import Sparkle
import XCTest
@testable import ErgoptiPlus

@MainActor
final class UpdateDecisionTests: XCTestCase {
	/// Stands for the three owners a router drives, and keeps what they were asked.
	private final class Owner: UpdateChecking, UpdateChannelSelecting, UpdateInstallConsenting {
		nonisolated(unsafe) var asked: [String] = []
		func checkForUpdates() { asked.append("check") }
		nonisolated func selectChannel(_ channel: String) { asked.append("channel " + channel) }
		func consentToInstall(version: String?) { asked.append("consent " + (version ?? "none")) }
	}

	private let token = String(repeating: "0f", count: LauncherLimits.updateConsentTokenCharacters / 2)

	private func router() -> UpdaterCommandRouter {
		UpdaterCommandRouter(knownChannels: ["dev"], consentToken: UpdateConsentToken(value: token), log: { _ in })
	}

	private func url(_ path: String) throws -> URL {
		try XCTUnwrap(URL(string: kUpdaterCommandScheme + "://updater" + path))
	}

	// MARK: - Menu commands

	/// A launcher that binds again, after a failed start of Sparkle, must not
	/// replay the command an earlier binding already served.
	func testACommandReceivedEarlyIsServedOnce() throws {
		let subject = router(), first = Owner(), second = Owner()
		XCTAssertTrue(subject.route(try url("/install/dev/v1.2/" + token)))
		subject.bind(first, channelSelector: first, installConsent: first)
		XCTAssertEqual(first.asked, ["channel dev", "consent 1.2", "check"])
		subject.bind(second, channelSelector: second, installConsent: second)
		XCTAssertEqual(second.asked, [])
	}

	func testAConsentReceivedEarlyIsReplacedByALaterPlainCheck() throws {
		let subject = router(), owner = Owner()
		XCTAssertTrue(subject.route(try url("/install/dev/v1.2/" + token)))
		XCTAssertTrue(subject.route(try url("/check")))
		subject.bind(owner, channelSelector: owner, installConsent: owner)
		XCTAssertEqual(owner.asked, ["channel dev", "consent none", "check"])
	}

	func testOnlyInstallTakesATagAndAToken() throws {
		let subject = router(), owner = Owner()
		subject.bind(owner, channelSelector: owner, installConsent: owner)
		for path in ["/check/dev/v1.2/" + token, "/channel/dev/v1.2/" + token, "", "/"] {
			XCTAssertFalse(subject.route(try url(path)), path)
		}
		XCTAssertEqual(owner.asked, [])
	}

	func testATagHasALengthTheMenuCanSend() {
		let longest = "v" + String(repeating: "1", count: LauncherLimits.releaseTagCharacters - 1)
		XCTAssertTrue(UpdaterCommandRouter.isReleaseTag(longest))
		XCTAssertFalse(UpdaterCommandRouter.isReleaseTag(longest + "1"))
	}

	func testOnlyTheTokenOfAnInstallIsHiddenFromTheLog() throws {
		for path in ["/install/dev/v1.2", "/check/a/b/c", "/check"] {
			XCTAssertEqual(UpdaterCommandRouter.loggedPath(try url(path)), path)
		}
		XCTAssertEqual(UpdaterCommandRouter.loggedPath(try url("/install/dev/v1.2/" + token)), "/install/dev/v1.2/<token>")
	}

	func testTheEmbeddedRuntimeReceivesThisLaunchsToken() {
		XCTAssertEqual(router().childConsentToken, token)
		// Every pair of characters comes from the random source, which left zeros here.
		XCTAssertEqual(UpdateConsentToken.generate(fill: { _ in errSecSuccess })?.value,
			String(repeating: "0", count: LauncherLimits.updateConsentTokenCharacters))
	}

	// MARK: - Offers and notices

	private func texts(without missing: String? = nil) -> UpdatePromptTexts? {
		UpdatePromptTexts(lookup: { key, arguments in key == missing ? nil : ([key] + arguments).joined(separator: " ") })
	}

	func testACatalogMissingAnyTextShowsNoPrompt() {
		XCTAssertNotNil(texts())
		XCTAssertFalse(UpdatePromptTexts.requiredKeys.isEmpty)
		for key in UpdatePromptTexts.requiredKeys { XCTAssertNil(texts(without: key), key) }
	}

	func testEachButtonMeansItsOwnChoice() throws {
		let texts = try XCTUnwrap(texts())
		let install = texts.updateFound(version: "2.0", informationOnly: false)
		XCTAssertEqual(install.prompt.message, "updater.update_found_body 2.0")
		XCTAssertEqual((-1...3).map { install.choice(at: $0) }, [.dismiss, .install, .dismiss, .skip, .dismiss])
		XCTAssertEqual(install.choice(at: nil), .dismiss, "closing the window")
		// A release with nothing to install offers no button that would try.
		let information = texts.updateFound(version: "2.0", informationOnly: true)
		XCTAssertEqual(information.prompt.buttons, ["updater.update_dialog_later", "updater.skip_version"])
		XCTAssertEqual((0...2).map { information.choice(at: $0) }, [.dismiss, .skip, .dismiss])
	}

	func testAnErrorLeadsToTheTextOfItsOwnDomain() {
		let key = UpdatePromptTexts.failureKey
		let refused = Int(SUError.downloadError.rawValue)
		XCTAssertEqual(key(NSURLErrorDomain, -1009), "updater.no_connection")
		XCTAssertEqual(key(SUSparkleErrorDomain, refused), "updater.no_connection")
		XCTAssertEqual(key("Another.Domain", refused), "updater.install_error", "the same number means something else there")
		for code in [SUError.appcastParseError, .appcastError, .resumeAppcastError] {
			XCTAssertEqual(key(SUSparkleErrorDomain, Int(code.rawValue)), "updater.no_connection")
		}
		for code in [SUError.runningFromDiskImageError, .runningTranslocated] {
			XCTAssertEqual(key(SUSparkleErrorDomain, Int(code.rawValue)), "updater.move_to_applications")
		}
	}

	// MARK: - Refusing Sparkle's own schedule

	private final class Settings: AutomaticUpdateSettings {
		var allowsAutomaticUpdates = false
		var automaticallyDownloadsUpdates = false
		var automaticallyChecksForUpdates = false
	}

	/// The log names the one setting to look at.
	func testARefusalNamesTheSettingThatCausesIt() {
		let settings = Settings()
		settings.automaticallyDownloadsUpdates = true
		XCTAssertEqual(UpdateConsentPolicy.refusal(for: settings),
			"automatic update downloads are enabled: Sparkle may download updates without asking")
		settings.allowsAutomaticUpdates = true
		XCTAssertEqual(UpdateConsentPolicy.refusal(for: settings),
			"SUAllowsAutomaticUpdates is true: Sparkle may download updates without asking")
		settings.automaticallyChecksForUpdates = true
		XCTAssertEqual(UpdateConsentPolicy.refusal(for: settings),
			"automatic checks are enabled: Sparkle would bypass the driver's cadence and pause")
	}
}
