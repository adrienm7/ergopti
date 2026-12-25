// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstalledGuestTests.swift

// ==============================================================================
// MODULE: Owned Runtime Installed Guest Tests
// DESCRIPTION:
// Whether a running process is the installed program the launcher started: the
// same process, started then, leading its group, signed for that role and running
// from the installed file. The process is real; its signature is the fixture's.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstalledGuestTests: XCTestCase {
	typealias Fixture = OwnedRuntimeInstalledPeerFixture
	private let images: [Fixture.Peer.Image] = [.console, .cli]
	private var fixture: Fixture!
	private var children: [pid_t] = []

	override func setUpWithError() throws { fixture = try Fixture() }
	override func tearDownWithError() throws {
		children.forEach(Fixture.end)
		try fixture.remove()
	}
	private func child(ownGroup: Bool = true) throws -> ergopti_owned_program_observation {
		let child = try Fixture.child(ownGroup: ownGroup)
		children.append(child)
		return ergopti_owned_program_observe(child)
	}
	private func leaf(_ observation: ergopti_owned_program_observation, _ image: Fixture.Peer.Image) -> Data? {
		Fixture.Peer.guestLeaf(observation, image, in: fixture.installation)
	}

	func testARunningInstalledProgramIsRecognizedByItsSigner() throws {
		let observed = try child()
		for image in images {
			fixture.answerWell()
			try fixture.recognize(image)
			XCTAssertEqual(leaf(observed, image), fixture.launcher.leaf)
			XCTAssertEqual(fixture.asked, ["guest \(observed.process_id)"])
			let bundle = fixture.runtime.appendingPathComponent(image.folders[0])
			fixture.guestPlace = bundle
			XCTAssertEqual(leaf(observed, image) != nil, image == .console, "only a bundle may be named instead of its program")
		}
	}

	func testAnotherProcessThanTheOneStartedIsRefusedBeforeItsSignature() throws {
		let observed = try child()
		let changes: [(String, (inout ergopti_owned_program_observation) -> Void)] = [
			("an error", { $0.error_code = ESRCH }), ("an ended process", { $0.nonlive = true }),
			("no process", { $0.process_id = 0; $0.process_group_id = 0 }), ("another group", { $0.process_group_id += 1 }),
			("another start", { $0.start_seconds += 1 }), ("another instant", { $0.start_microseconds += 1 }),
		]
		try fixture.recognize(.console)
		for (name, change) in changes {
			var other = observed
			change(&other)
			XCTAssertNil(leaf(other, .console), name)
		}
		XCTAssertNil(leaf(try child(ownGroup: false), .console), "a member of our own group")
		XCTAssertEqual(fixture.asked, [])
		Fixture.end(try XCTUnwrap(children.first))
		children.removeFirst()
		XCTAssertNil(leaf(observed, .console), "the process has ended")
	}

	func testTheSameBirthIsEveryFieldOfTheKernelAnswer() throws {
		let observed = try child()
		XCTAssertTrue(Fixture.Peer.sameBirth(observed, observed))
		let changes: [(inout ergopti_owned_program_observation) -> Void] = [
			{ $0.error_code = ESRCH }, { $0.nonlive = true }, { $0.process_id += 1 }, { $0.process_group_id += 1 },
			{ $0.start_seconds += 1 }, { $0.start_microseconds += 1 },
		]
		for (index, change) in changes.enumerated() {
			var current = observed
			change(&current)
			XCTAssertFalse(Fixture.Peer.sameBirth(observed, current), "field \(index)")
		}
	}

	func testOnlyTheCommandLineProgramMustBeOurOwnChild() throws {
		XCTAssertTrue(Fixture.Peer.fixtureCurrentNativeParent(try child().process_id))
		for identifier in [0, -1, 1, getpid()] { XCTAssertFalse(Fixture.Peer.fixtureCurrentNativeParent(identifier)) }
		// A process of ours that another one started: a shell's own child, in its own group through `set -m`.
		let shell = Process(), output = Pipe()
		shell.executableURL = URL(fileURLWithPath: "/bin/bash")
		shell.arguments = ["-c", "set -m; sleep 60 >/dev/null & echo $!; wait"]
		shell.standardOutput = output
		try shell.run()
		defer { shell.terminate(); shell.waitUntilExit() }
		let text = String(decoding: output.fileHandleForReading.availableData, as: UTF8.self)
		let grandchild = try XCTUnwrap(pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)))
		defer { kill(grandchild, SIGKILL) }
		let observed = ergopti_owned_program_observe(grandchild)
		for image in images {
			try fixture.recognize(image)
			XCTAssertEqual(leaf(observed, image) != nil, image == .console)
		}
	}

	func testEachAnswerOfSecurityAboutTheProcessMustHold() throws {
		let observed = try child(), missing = errSecCSStaticCodeNotFound
		let guards: [(String, () -> Void)] = [
			("no code", { self.fixture.guest = nil }),
			("no file", { self.fixture.forgetGuestFile() }),
			("no signer", { self.fixture.guestLeaf = nil }),
			("another role", { self.fixture.guestFields[kSecCodeInfoIdentifier as String] = Identifiers.SigningIds.remapCore }),
			("another program", { self.fixture.guestFields[kSecCodeInfoMainExecutable as String] = self.fixture.launcher.program }),
			("no program", { self.fixture.guestFields[kSecCodeInfoMainExecutable as String] = nil }),
			("no place", { self.fixture.guestPlace = nil }),
			("another place", { self.fixture.guestPlace = self.fixture.runtime }),
			("a file lost after the signature", {
				let first = self.fixture.installation.surroundings.system.staticCode
				var calls = 0
				self.fixture.installation.surroundings.system.staticCode = { calls += 1; return calls == 1 ? first($0) : (missing, first($0).1) }
			}),
			("information lost after the signature", {
				let first = self.fixture.installation.surroundings.system.information
				var calls = 0
				self.fixture.installation.surroundings.system.information = { calls += 1; return calls == 1 ? first($0) : (missing, first($0).1) }
			}),
		]
		for image in images {
			for (name, breaking) in guards {
				fixture.answerWell()
				try fixture.recognize(image)
				breaking()
				XCTAssertNil(leaf(observed, image), name)
			}
		}
	}

	func testAProcessThatEndsDuringTheCheckIsRefused() throws {
		let observed = try child()
		try fixture.recognize(.console)
		let path = fixture.installation.surroundings.path
		fixture.installation.surroundings.path = { code in
			self.children.forEach(Fixture.end)
			self.children = []
			return path(code)
		}
		XCTAssertNil(leaf(observed, .console))
	}

	func testALeaseRecognizesOnlyItsOwnSignerWhileItHolds() throws {
		let observed = try child()
		for image in images {
			fixture.answerWell()
			try fixture.recognize(image)
			let peer = try XCTUnwrap(fixture.acquire())
			let lease: Fixture.Peer.ImageLease = try XCTUnwrap(image == .cli ? peer.acquireCLIImage() : peer.acquireConsoleImage())
			XCTAssertTrue(lease.guestCurrent(observed))
			fixture.guestLeaf = Data("another signer".utf8)
			XCTAssertFalse(lease.guestCurrent(observed))
			fixture.guestLeaf = fixture.launcher.leaf
			let extra = fixture.runtime.appendingPathComponent("extra"), guest = fixture.guest
			fixture.installation.guest = { _ in guest }
			try Data().write(to: extra)
			XCTAssertFalse(lease.guestCurrent(observed), "the runtime changed")
			lease.requestRetirement()
			XCTAssertFalse(lease.guestCurrent(observed))
			peer.requestRetirement()
			XCTAssertTrue(peer.retired())
			try FileManager.default.removeItem(at: extra)
		}
	}

	func testARuntimeChangedDuringTheCheckIsRefused() throws {
		let observed = try child(), extra = fixture.runtime.appendingPathComponent("extra")
		try fixture.recognize(.cli)
		fixture.installation.guest = { [guest = fixture.guest] _ in
			try? Data().write(to: extra)
			return guest
		}
		let peer = try XCTUnwrap(fixture.acquire())
		let lease = try XCTUnwrap(peer.acquireCLIImage())
		XCTAssertFalse(lease.guestCurrent(observed))
		lease.requestRetirement()
		peer.requestRetirement()
		XCTAssertTrue(peer.retired())
	}
}
#endif
