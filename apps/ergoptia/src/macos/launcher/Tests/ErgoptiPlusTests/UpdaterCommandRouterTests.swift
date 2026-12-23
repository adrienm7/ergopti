// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/UpdaterCommandRouterTests.swift

import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

/// One updater command URL text under the router's scheme.
private func command(_ rest: String) -> String {
	kUpdaterCommandScheme + "://" + rest
}

/// This launch's consent token in the tests: well formed, and known to the router.
private let consentTokenText = String(repeating: "0123456789abcdef", count: LauncherLimits.updateConsentTokenCharacters / 16)

/// An install command URL text carrying a consent token.
private func install(_ channelAndTag: String, token: String = consentTokenText) -> String {
	command("updater/install/" + channelAndTag + "/" + token)
}

/// Ordered record of what the router asked for, shared by both spies.
private final class Journal {
	private(set) var events: [String] = []

	func record(_ event: String) {
		events.append(event)
	}
}

/// Non-isolated like the protocol it conforms to.
private final class ChannelSelectorSpy: UpdateChannelSelecting {
	private let journal: Journal

	init(_ journal: Journal) {
		self.journal = journal
	}

	func selectChannel(_ channel: String) {
		journal.record("select:" + channel)
	}
}

/// Records the consent the router hands the user driver before each check.
@MainActor
private final class InstallConsentSpy: UpdateInstallConsenting {
	private let journal: Journal

	init(_ journal: Journal) {
		self.journal = journal
	}

	func consentToInstall(version: String?) {
		journal.record("consent:" + (version ?? "none"))
	}
}

@MainActor
final class UpdaterCommandRouterTests: XCTestCase {
	private final class UpdateCheckerSpy: UpdateChecking {
		private let journal: Journal

		init(_ journal: Journal) {
			self.journal = journal
		}

		func checkForUpdates() {
			XCTAssertTrue(Thread.isMainThread)
			journal.record("check")
		}
	}

	/// The router holds its checker and selector weakly, as it holds the
	/// launcher's controller and feed. A spy discarded with `_` is released at
	/// once and the router then only queues, so the test keeps both alive here.
	private var retainedSpies: [AnyObject] = []

	private func boundRouter(_ journal: Journal) -> UpdaterCommandRouter {
		let checker = UpdateCheckerSpy(journal)
		let selector = ChannelSelectorSpy(journal)
		let consent = InstallConsentSpy(journal)
		retainedSpies = [checker, selector, consent]
		let router = makeRouter(journal)
		router.bind(checker, channelSelector: selector, installConsent: consent)
		return router
	}

	/// A router of two channels holding the tests' consent token; its log lines go to the journal.
	private func makeRouter(_ journal: Journal) -> UpdaterCommandRouter {
		UpdaterCommandRouter(knownChannels: ["main", "dev"],
							 consentToken: UpdateConsentToken(value: consentTokenText),
							 log: { journal.record("log:" + $0) })
	}

	func testExactCommandChecksOnce() throws {
		let journal = Journal()
		let router = boundRouter(journal)

		XCTAssertTrue(router.route(try XCTUnwrap(URL(string: command("updater/check")))))
		XCTAssertEqual(journal.events, ["consent:none", "check"])
	}

	func testChannelCheckSelectsTheChannelBeforeChecking() throws {
		let journal = Journal()
		let router = boundRouter(journal)

		XCTAssertTrue(router.route(try XCTUnwrap(URL(string: command("updater/check/dev")))))
		XCTAssertEqual(journal.events, ["select:dev", "consent:none", "check"],
			"a plain check withdraws any earlier consent: Sparkle asks")
	}

	/// Field report 2026-12-20: « Mettre à jour vers v1.2.1-dev.7 » sent a
	/// check, and Sparkle asked « Installer / Plus tard / Ignorer » again. The
	/// install command consents to that exact version before the check.
	func testInstallCommandConsentsToTheNamedReleaseBeforeChecking() throws {
		let journal = Journal()
		let router = boundRouter(journal)

		XCTAssertTrue(router.route(try XCTUnwrap(URL(string: install("dev/v1.2.1-dev.7")))))
		XCTAssertEqual(journal.events, ["select:dev", "consent:1.2.1-dev.7", "check"])
	}

	/// TODO of 2026-12-18: any process may open the scheme, so an install
	/// without this launch's token must not skip Sparkle's prompt.
	func testInstallWithAnotherTokenOnlyChecksAndSparkleAsks() throws {
		let journal = Journal()
		let router = boundRouter(journal)
		let forged = String(repeating: "f", count: LauncherLimits.updateConsentTokenCharacters)

		XCTAssertTrue(router.route(try XCTUnwrap(URL(string: install("dev/v1.2.1-dev.7", token: forged)))))
		XCTAssertEqual(journal.events.filter { !$0.hasPrefix("log:") }, ["select:dev", "consent:none", "check"])
		XCTAssertEqual(journal.events.filter { $0.hasPrefix("log:") }.count, 1, "the refused consent is logged")
		XCTAssertFalse(journal.events.contains { $0.contains(forged) || $0.contains(consentTokenText) },
			"no token reaches the log")
	}

	func testInstallWithoutALauncherTokenAlwaysAsks() throws {
		let journal = Journal()
		let checker = UpdateCheckerSpy(journal)
		let selector = ChannelSelectorSpy(journal)
		let consent = InstallConsentSpy(journal)
		retainedSpies = [checker, selector, consent]
		let router = UpdaterCommandRouter(knownChannels: ["dev"], consentToken: nil, log: { _ in })
		router.bind(checker, channelSelector: selector, installConsent: consent)

		XCTAssertNil(router.childConsentToken)
		XCTAssertTrue(router.route(try XCTUnwrap(URL(string: install("dev/v1.2.1")))))
		XCTAssertEqual(journal.events, ["select:dev", "consent:none", "check"])
	}

	func testLoggedPathHidesTheToken() throws {
		let url = try XCTUnwrap(URL(string: install("dev/v1.2.1")))
		XCTAssertEqual(UpdaterCommandRouter.loggedPath(url), "/install/dev/v1.2.1/<token>")
		let check = try XCTUnwrap(URL(string: command("updater/check/dev")))
		XCTAssertEqual(UpdaterCommandRouter.loggedPath(check), "/check/dev")
	}

	func testGeneratedTokensAreWellFormedAndFresh() throws {
		let first = try XCTUnwrap(UpdateConsentToken.generate())
		let second = try XCTUnwrap(UpdateConsentToken.generate())
		XCTAssertTrue(UpdateConsentToken.isWellFormed(first.value))
		XCTAssertNotEqual(first.value, second.value)
		XCTAssertNil(UpdateConsentToken.generate(fill: { _ in errSecAllocate }), "a failed draw yields no token")
		XCTAssertNil(UpdateConsentToken(value: "abc"))
		XCTAssertNil(UpdateConsentToken(value: consentTokenText.uppercased()))
		XCTAssertTrue(first.admits(first.value))
		XCTAssertFalse(first.admits(second.value))
		XCTAssertFalse(first.admits(String(first.value.dropLast())))
	}

	func testInstallRejectsAnythingButARegistryChannelAndAReleaseTag() throws {
		let journal = Journal()
		let router = boundRouter(journal)
		let rejected: [String] = [
			install("dev/1.2.1"),
			install("dev/v"),
			install("dev/vX"),
			install("dev/v1.2/"),
			install("dev/v1%2E2"),
			install("dev/v1_2"),
			install("beta/v1.2.1"),
			install("v1.2.1"),
			install("dev/v1.2.1/again"),
			install("dev/v1.2.1") + "?x=1",
			install("dev/v1.2.1") + "/",
			install("dev/v" + String(repeating: "1", count: 64)),
			// The token is exact lowercase hexadecimal of the registry length.
			command("updater/install/dev/v1.2.1"),
			install("dev/v1.2.1", token: String(consentTokenText.dropLast())),
			install("dev/v1.2.1", token: consentTokenText + "0"),
			install("dev/v1.2.1", token: consentTokenText.uppercased()),
			install("dev/v1.2.1", token: String(consentTokenText.dropLast()) + "g"),
		]

		for rawURL in rejected {
			XCTAssertFalse(router.route(try XCTUnwrap(URL(string: rawURL))), rawURL)
		}
		XCTAssertEqual(journal.events, [])
	}

	func testReleaseTagRuleMatchesTheLuaAdapter() {
		for tag in ["v1.2.1", "v1.2.1-dev.7", "v0.0.0-dev.150", "v2"] {
			XCTAssertTrue(UpdaterCommandRouter.isReleaseTag(tag), tag)
		}
		for tag in ["", "v", "1.2.1", "vX", "v1 2", "v1/2", "v1%2F", "v1.é", "V1.2"] {
			XCTAssertFalse(UpdaterCommandRouter.isReleaseTag(tag), tag)
		}
	}

	func testChannelCommandSelectsWithoutChecking() throws {
		let journal = Journal()
		let router = boundRouter(journal)

		XCTAssertTrue(router.route(try XCTUnwrap(URL(string: command("updater/channel/main")))))
		XCTAssertEqual(journal.events, ["select:main"])
	}

	func testRejectsEveryNonExactCommandComponent() throws {
		let journal = Journal()
		let router = boundRouter(journal)
		let rejected: [String] = [
			"https://updater/check",
			command("other/check"),
			command("updater/other"),
			command("updater/check?again=true"),
			command("updater/check#fragment"),
			command("user@updater/check"),
			command("updater:42/check"),
			command("updater/check/beta"),
			command("updater/check/Dev"),
			command("updater/check/"),
			command("updater/check/dev/"),
			command("updater/channel/main/"),
			command("updater/%63heck"),
			command("updater/check%2Fdev"),
			command("updater/check/dev/again"),
			command("updater/channel"),
			command("updater/channel/stable"),
			command("updater/install/dev"),
		]

		for rawURL in rejected {
			XCTAssertFalse(router.route(try XCTUnwrap(URL(string: rawURL))), rawURL)
		}
		XCTAssertEqual(journal.events, [])
	}

	func testCoalescesCommandsReceivedBeforeControllerBinding() throws {
		let journal = Journal()
		let checker = UpdateCheckerSpy(journal)
		let selector = ChannelSelectorSpy(journal)
		let consent = InstallConsentSpy(journal)
		let router = makeRouter(journal)
		let command = try XCTUnwrap(URL(string: command("updater/check/dev")))

		XCTAssertTrue(router.route(command))
		XCTAssertTrue(router.route(command))
		XCTAssertEqual(journal.events, [])
		router.bind(checker, channelSelector: selector, installConsent: consent)
		XCTAssertEqual(journal.events, ["select:dev", "consent:none", "check"])
	}

	func testCoalescedInstallKeepsItsConsentUntilBinding() throws {
		let journal = Journal()
		let checker = UpdateCheckerSpy(journal)
		let selector = ChannelSelectorSpy(journal)
		let consent = InstallConsentSpy(journal)
		let router = makeRouter(journal)

		XCTAssertTrue(router.route(try XCTUnwrap(URL(string: install("dev/v1.2.1-dev.7")))))
		XCTAssertEqual(journal.events, [])
		router.bind(checker, channelSelector: selector, installConsent: consent)
		XCTAssertEqual(journal.events, ["select:dev", "consent:1.2.1-dev.7", "check"])
	}

	func testDefaultChannelsAreTheGeneratedRegistry() throws {
		let journal = Journal()
		let checker = UpdateCheckerSpy(journal)
		let selector = ChannelSelectorSpy(journal)
		let consent = InstallConsentSpy(journal)
		retainedSpies = [checker, selector, consent]
		let router = UpdaterCommandRouter(consentToken: UpdateConsentToken.generate(), log: { _ in })
		router.bind(checker, channelSelector: selector, installConsent: consent)

		for channel in kUpdateChannelFeeds.keys.sorted() {
			XCTAssertTrue(router.route(try XCTUnwrap(URL(string: command("updater/channel/") + channel))))
		}
		XCTAssertEqual(journal.events, kUpdateChannelFeeds.keys.sorted().map { "select:" + $0 })
	}
}
