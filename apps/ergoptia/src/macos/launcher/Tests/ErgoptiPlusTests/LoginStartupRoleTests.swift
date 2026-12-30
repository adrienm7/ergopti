// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LoginStartupRoleTests.swift

// ==============================================================================
// MODULE: Login Startup Role Tests
// DESCRIPTION:
// The role that reads or changes whether the app opens at login: it answers one
// word and one status, and only for the app itself.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class LoginStartupRoleTests: XCTestCase {
	private struct Refused: Error {}
	private var state = LoginStartupState.disabled, calls: [String] = [], said: [String] = []
	private var app = URL(fileURLWithPath: "/Applications/An.app"), identifier: String? = kErgoptiBundleId, known = true

	private func run(_ words: String..., fails: Bool = false) -> Int32 {
		calls = []; said = []
		let service = LoginStartupService(state: { self.state }, enable: { self.calls.append("enable"); if fails { throw Refused() }; self.state = .enabled },
			disable: { self.calls.append("disable"); self.state = .disabled }, requestApproval: { self.calls.append("ask") })
		return LoginStartupWorker.run(arguments: ["launcher", "--login-startup"] + words, identifier: identifier, bundle: app,
			service: { self.known ? service : nil }, write: { self.said.append($0) })
	}

	func testTheStateIsReadWithoutChangingIt() {
		for (state, word) in [(LoginStartupState.enabled, "enabled"), (.disabled, "disabled"), (.approval, "approval"), (.unavailable, "unavailable")] {
			self.state = state
			XCTAssertEqual(run("status"), 0)
			XCTAssertEqual(said, [word]); XCTAssertEqual(calls, [])
		}
	}

	func testATurnIsAppliedAndItsResultSaid() {
		XCTAssertEqual(run("toggle"), 0)
		XCTAssertEqual(said, ["enabled"]); XCTAssertEqual(calls, ["enable"])
		XCTAssertEqual(run("toggle"), 0)
		XCTAssertEqual(said, ["disabled"]); XCTAssertEqual(calls, ["disable"])
		state = .approval
		XCTAssertEqual(run("toggle"), 0)
		XCTAssertEqual(said, ["approval"]); XCTAssertEqual(calls, ["ask"])
	}

	func testARefusalOfTheSystemSaysNothing() {
		XCTAssertEqual(run("toggle", fails: true), 70)
		XCTAssertEqual(said, []); XCTAssertEqual(state, .disabled)
		known = false
		for word in ["status", "toggle"] { XCTAssertEqual(run(word), 69); XCTAssertEqual(said, ["unavailable"], "an older macOS") }
	}

	func testOnlyTheAppItselfIsRegistered() {
		for words in [[], ["other"], ["status", "more"]] {
			XCTAssertEqual(LoginStartupWorker.run(arguments: ["launcher", "--login-startup"] + words, identifier: identifier, bundle: app, service: { XCTFail("nothing is asked"); return nil }, write: { _ in }), 64)
		}
		identifier = Identifiers.BundleIds.hammerspoon
		XCTAssertEqual(run("toggle"), 64)
		identifier = nil
		XCTAssertEqual(run("toggle"), 64)
		identifier = kErgoptiBundleId; app = URL(fileURLWithPath: "/usr/bin/program")
		XCTAssertEqual(run("toggle"), 64)
		XCTAssertEqual(said, []); XCTAssertEqual(calls, [])
	}
}
