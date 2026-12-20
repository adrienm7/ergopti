// static/ergopti_plus/macos/launcher/Tests/ErgoptiPlusTests/UpdaterCommandRouterTests.swift

import Foundation
import XCTest
@testable import ErgoptiPlus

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
		let router = UpdaterCommandRouter(knownChannels: ["main", "dev"])
		router.bind(checker, channelSelector: selector, installConsent: consent)
		return router
	}

	func testExactCommandChecksOnce() throws {
		let journal = Journal()
		let router = boundRouter(journal)

		XCTAssertTrue(router.route(try XCTUnwrap(URL(string: "ergoptiplus://updater/check"))))
		XCTAssertEqual(journal.events, ["consent:none", "check"])
	}

	func testChannelCheckSelectsTheChannelBeforeChecking() throws {
		let journal = Journal()
		let router = boundRouter(journal)

		XCTAssertTrue(router.route(try XCTUnwrap(URL(string: "ergoptiplus://updater/check/dev"))))
		XCTAssertEqual(journal.events, ["select:dev", "consent:none", "check"],
			"a plain check withdraws any earlier consent: Sparkle asks")
	}

	/// Field report 2026-12-20: « Mettre à jour vers v1.2.1-dev.7 » sent a
	/// check, and Sparkle asked « Installer / Plus tard / Ignorer » again. The
	/// install command consents to that exact version before the check.
	func testInstallCommandConsentsToTheNamedReleaseBeforeChecking() throws {
		let journal = Journal()
		let router = boundRouter(journal)

		XCTAssertTrue(router.route(try XCTUnwrap(URL(string: "ergoptiplus://updater/install/dev/v1.2.1-dev.7"))))
		XCTAssertEqual(journal.events, ["select:dev", "consent:1.2.1-dev.7", "check"])
	}

	func testInstallRejectsAnythingButARegistryChannelAndAReleaseTag() throws {
		let journal = Journal()
		let router = boundRouter(journal)
		let rejected = [
			"ergoptiplus://updater/install/dev/1.2.1",
			"ergoptiplus://updater/install/dev/v",
			"ergoptiplus://updater/install/dev/vX",
			"ergoptiplus://updater/install/dev/v1.2/",
			"ergoptiplus://updater/install/dev/v1%2E2",
			"ergoptiplus://updater/install/dev/v1_2",
			"ergoptiplus://updater/install/beta/v1.2.1",
			"ergoptiplus://updater/install/v1.2.1",
			"ergoptiplus://updater/install/dev/v1.2.1/again",
			"ergoptiplus://updater/install/dev/v1.2.1?x=1",
			"ergoptiplus://updater/install/dev/v" + String(repeating: "1", count: 64),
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

		XCTAssertTrue(router.route(try XCTUnwrap(URL(string: "ergoptiplus://updater/channel/main"))))
		XCTAssertEqual(journal.events, ["select:main"])
	}

	func testRejectsEveryNonExactCommandComponent() throws {
		let journal = Journal()
		let router = boundRouter(journal)
		let rejected = [
			"https://updater/check",
			"ergoptiplus://other/check",
			"ergoptiplus://updater/other",
			"ergoptiplus://updater/check?again=true",
			"ergoptiplus://updater/check#fragment",
			"ergoptiplus://user@updater/check",
			"ergoptiplus://updater:42/check",
			"ergoptiplus://updater/check/beta",
			"ergoptiplus://updater/check/Dev",
			"ergoptiplus://updater/check/",
			"ergoptiplus://updater/check/dev/",
			"ergoptiplus://updater/channel/main/",
			"ergoptiplus://updater/%63heck",
			"ergoptiplus://updater/check%2Fdev",
			"ergoptiplus://updater/check/dev/again",
			"ergoptiplus://updater/channel",
			"ergoptiplus://updater/channel/stable",
			"ergoptiplus://updater/install/dev",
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
		let router = UpdaterCommandRouter(knownChannels: ["main", "dev"])
		let command = try XCTUnwrap(URL(string: "ergoptiplus://updater/check/dev"))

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
		let router = UpdaterCommandRouter(knownChannels: ["main", "dev"])

		XCTAssertTrue(router.route(try XCTUnwrap(URL(string: "ergoptiplus://updater/install/dev/v1.2.1-dev.7"))))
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
		let router = UpdaterCommandRouter()
		router.bind(checker, channelSelector: selector, installConsent: consent)

		for channel in kUpdateChannelFeeds.keys.sorted() {
			XCTAssertTrue(router.route(try XCTUnwrap(URL(string: "ergoptiplus://updater/channel/" + channel))))
		}
		XCTAssertEqual(journal.events, kUpdateChannelFeeds.keys.sorted().map { "select:" + $0 })
	}
}
