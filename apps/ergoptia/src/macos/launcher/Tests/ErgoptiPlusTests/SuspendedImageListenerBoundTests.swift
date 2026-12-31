// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/SuspendedImageListenerBoundTests.swift

// ==============================================================================
// MODULE: Suspended Image Listener Bound Tests
// DESCRIPTION:
// The word an engine gives its guardian once it listens: taken only from the very
// image that was admitted, whole, with the right mark and in time. The engine is a
// copy of Perl, whose own calls reach a local socket and close half of it.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class SuspendedImageListenerBoundTests: XCTestCase {
	private var scene: SuspendedImageGuardianScene!
	private let mark = "0123456789abcdef0123456789abcdef"
	private var bound: String { "V1 LISTENER_BOUND " + mark }
	/// Ended by its guardian, which asks before it kills, and every file closed.
	private var ended: [String] { suspendedImageRetired(128 + SIGTERM) }

	override func setUpWithError() throws {
		scene = try SuspendedImageGuardianScene()
		try FileManager.default.removeItem(atPath: scene.engine)
		try FileManager.default.copyItem(at: try interpreter(), to: URL(fileURLWithPath: scene.engine))
		XCTAssertEqual(chmod(scene.engine, 0o700), 0)
		var image = stat()
		XCTAssertEqual(lstat(scene.engine, &image), 0)
		scene.request["device"] = String(UInt32(bitPattern: Int32(truncatingIfNeeded: image.st_dev))); scene.request["inode"] = String(image.st_ino)
		scene.request["listener_event"] = true
	}
	override func tearDownWithError() throws { try scene.remove() }

	/// The real interpreter: on a Mac `/usr/bin/perl` only leads to the version it chooses, which is another image.
	private func interpreter() throws -> URL {
		let folder = "/usr/bin/", names = try FileManager.default.contentsOfDirectory(atPath: folder)
		let versions = names.filter { $0.range(of: "^perl5\\.[0-9]+$", options: .regularExpression) != nil }.sorted()
		return URL(fileURLWithPath: folder + (versions.last ?? "perl")).resolvingSymlinksInPath()
	}

	/// Perl that reaches the guardian: `$notice` is the open socket.
	private let reach = """
	$SIG{PIPE} = 'IGNORE'; $| = 1;
	my $path = $ENV{ERGOPTI_OLLAMA_LISTENER_SOCKET}; my $mark = $ENV{ERGOPTI_OLLAMA_LISTENER_EVENT};
	my $place = $^O eq 'darwin' ? pack('CCa*x', length($path) + 3, 1, $path) : pack('Sa*x', 1, $path);
	sub reach { socket($notice, 1, 1, 0) or exit 71; connect($notice, $place) or exit 72; }
	sub said { my $name = shift; open(my $file, '>', $name) or exit 73; close($file); }
	"""
	/// Says its word, closes its half and waits until the guardian closed the other one.
	private let word = "syswrite($notice, \"V1 LISTENER_BOUND $mark\\n\"); shutdown($notice, 1); sysread($notice, my $end, 1);"

	/// A guardian whose engine runs this script.
	private func active(_ script: String, milliseconds: Int = 20_000) throws -> LauncherRoleProcess {
		scene.request["remaining_ms"] = milliseconds
		try scene.serve(reach + "\n" + script)
		let guardian = try scene.start()
		XCTAssertEqual(guardian.next()?.hasPrefix("V1 IMAGE_READY "), true)
		try scene.release()
		guardian.say("ACTIVATE\n")
		XCTAssertEqual(guardian.next(), "V1 ACTIVE")
		return guardian
	}
	/// What it says to its end, apart from its waits.
	private func rest(_ guardian: LauncherRoleProcess) -> [String] { guardian.rest().filter { !$0.hasPrefix("V1 PENDING ") } }

	/// It is told once, and an engine that said it may outlive the time it had to say it.
	func testAnEngineThatListensIsToldOnceAndOutlivesItsLimit() throws {
		let guardian = try active("reach(); \(word) said('taken'); sleep 60;", milliseconds: 3000), began = Date()
		defer { guardian.end() }
		XCTAssertEqual(guardian.next(), bound)
		LeaseGuardianFixture.until("the guardian closed its half") { self.scene.exists("taken") }
		LeaseGuardianFixture.until("its limit has passed") { Date().timeIntervalSince(began) > 4 }
		guardian.say("CANCEL\n")
		XCTAssertEqual(rest(guardian), ended)
		XCTAssertEqual(guardian.exit(), 0)
		XCTAssertGreaterThan(Date().timeIntervalSince(began), 3.5, "it was not ended at its limit")
	}

	/// A word in two pieces is one word: the guardian waits for its end without a hurry.
	func testAWordInPiecesIsTakenAtItsEnd() throws {
		let slow = "syswrite($notice, \"V1 LISTENER_\"); select(undef, undef, undef, 0.3); syswrite($notice, \"BOUND $mark\\n\"); said('whole'); " +
			"select(undef, undef, undef, 0.3); said('ending'); shutdown($notice, 1); sysread($notice, my $end, 1);"
		let guardian = try active("reach(); \(slow) exit 0;")
		defer { guardian.end() }
		XCTAssertEqual(guardian.next(), bound)
		XCTAssertTrue(scene.exists("ending"), "nothing was told before the end of the word")
		XCTAssertEqual(rest(guardian), suspendedImageRetired(0))
		XCTAssertEqual(guardian.exit(), 0)
	}

	/// Another mark, another word or more than one: the engine is ended.
	func testAWordThatIsNotItsOwnEndsTheEngine() throws {
		let other = String(mark.reversed())
		for said in ["V1 LISTENER_BOUND \(other)\\n", "V1 LISTENER_READY $mark\\n", "V1 LISTENER_BOUND $mark", "", "V1 LISTENER_BOUND $mark\\n$mark"] {
			let guardian = try active("reach(); syswrite($notice, \"\(said)\"); shutdown($notice, 1); sleep 60;")
			defer { guardian.end() }
			XCTAssertEqual(rest(guardian), ended, said)
			XCTAssertEqual(guardian.exit(), 0, said)
			try renewSecrets()
		}
	}

	/// The word of a program the engine started proves nothing about the engine.
	func testTheWordOfAnotherProgramEndsTheEngine() throws {
		let guardian = try active("my $child = fork(); if (!$child) { reach(); \(word) exit 0; } sleep 60;")
		defer { guardian.end() }
		XCTAssertEqual(rest(guardian), ended)
		XCTAssertEqual(guardian.exit(), 0)
	}

	/// Silence is not a word: at its limit the engine is ended, whether it never came or never finished.
	func testAnEngineThatNeverSaysItListensIsEndedAtItsLimit() throws {
		for script in ["said('ran');", "reach(); syswrite($notice, \"V1 LISTENER_BOUND $mark\\n\"); said('ran');"] {
			let guardian = try active(script + " sleep 60;", milliseconds: 3000), began = Date()
			defer { guardian.end() }
			XCTAssertEqual(rest(guardian), ended, script)
			XCTAssertEqual(guardian.exit(), 0, script)
			XCTAssertTrue(scene.exists("ran"), script)
			XCTAssertLessThan(Date().timeIntervalSince(began), 10, script)
			try FileManager.default.removeItem(atPath: scene.home.path + "/ran")
			try renewSecrets()
		}
	}

	/// Nobody hears that it listens: the engine is ended, for nobody would ever use it.
	func testAnEngineWhoseWordReachesNobodyIsEnded() throws {
		let guardian = try active("select(undef, undef, undef, 0.05) until -e 'go'; reach(); \(word) sleep 60;"), began = Date()
		defer { guardian.end() }
		guardian.stopListening()
		try scene.write("", scene.home.path + "/go")
		XCTAssertEqual(guardian.exit(), 74)
		XCTAssertLessThan(Date().timeIntervalSince(began), 10)
	}

	/// An engine that listened and ended by itself, whose folder is no longer the guardian's: what is left is told
	/// once, waited for without working, and makes the end a failure.
	func testAnEndThatWaitsForItsFolderIsToldOnce() throws {
		let change = "(my $folder = $path) =~ s{/notice$}{}; open(my $file, '>', 'folder') or exit 74; print $file $folder; close($file); chmod(0500, $folder) or exit 75;"
		let guardian = try active("reach(); \(word) \(change) exit 0;")
		defer { guardian.end() }
		XCTAssertEqual(guardian.next(), bound)
		var said: [String] = []
		let worked = ProcessorTime.ofChildren {
			said = guardian.rest()
			XCTAssertEqual(guardian.exit(), 74)
		}
		XCTAssertEqual(said, ["V1 PENDING \(EIO)"] + suspendedImageRetired(0))
		XCTAssertLessThan(worked, LauncherTimings.listenerReleaseGrace.seconds / 2)
		let folder = try scene.text("folder")
		XCTAssertEqual(chmod(folder, 0o700), 0)
		XCTAssertEqual(unlink(folder + "/notice"), 0)
		XCTAssertEqual(rmdir(folder), 0)
	}

	/// Until the engine listens, a file its guardian admitted may not change: it is ended long before its limit.
	func testAnEngineWhoseFilesChangeBeforeItListensIsEndedAtOnce() throws {
		let changes: [(String, () throws -> Void)] = [
			("session", { XCTAssertEqual(chmod(self.scene.session, 0o644), 0) }),
			("network", { XCTAssertEqual(chmod(self.scene.network, 0o644), 0) }),
			("worker", {
				let file = try XCTUnwrap(FileHandle(forWritingAtPath: self.scene.worker))
				try file.seekToEnd(); try file.write(contentsOf: Data("more".utf8)); try file.close()
			})
		]
		for (name, change) in changes {
			let guardian = try active("said('ran'); sleep 60;"), began = Date()
			defer { guardian.end() }
			LeaseGuardianFixture.until("the engine runs") { self.scene.exists("ran") }
			try change()
			XCTAssertEqual(rest(guardian), ended, name)
			XCTAssertEqual(guardian.exit(), 0, name)
			XCTAssertLessThan(Date().timeIntervalSince(began), 10, name)
			for path in [scene.session, scene.network] { XCTAssertEqual(chmod(path, 0o600), 0) }
			try FileManager.default.removeItem(atPath: scene.home.path + "/ran")
			try renewSecrets()
		}
	}

	/// Once it listens they have served: their change no longer ends it.
	func testTheFilesOfAnEngineThatListensMayChange() throws {
		let guardian = try active("reach(); \(word) said('taken'); select(undef, undef, undef, 0.2) until -e 'changed'; select(undef, undef, undef, 0.5); said('alive'); sleep 60;")
		defer { guardian.end() }
		XCTAssertEqual(guardian.next(), bound)
		LeaseGuardianFixture.until("the guardian closed its half") { self.scene.exists("taken") }
		XCTAssertEqual(chmod(scene.session, 0o644), 0)
		try scene.write("", scene.home.path + "/changed")
		LeaseGuardianFixture.until("the engine still runs") { self.scene.exists("alive") }
		guardian.say("CANCEL\n")
		XCTAssertEqual(rest(guardian), ended)
		XCTAssertEqual(guardian.exit(), 0)
	}

	/// An engine that waits for its secrets has nothing to say yet: its empty files do not end it.
	func testAnEngineThatWaitsForItsSecretsIsLeftInPeace() throws {
		try scene.serve(reach + "\nreach(); \(word) exit 0;")
		let guardian = try scene.start()
		defer { guardian.end() }
		XCTAssertEqual(guardian.next()?.hasPrefix("V1 IMAGE_READY "), true)
		Thread.sleep(forTimeInterval: LauncherTimings.testGuardianSettle.seconds)
		try scene.release()
		guardian.say("ACTIVATE\n")
		XCTAssertEqual(guardian.next(), "V1 ACTIVE")
		XCTAssertEqual(guardian.next(), bound)
		XCTAssertEqual(rest(guardian), suspendedImageRetired(0))
		XCTAssertEqual(guardian.exit(), 0)
	}

	/// The files of the secrets, empty again for the next guardian: the same files, which the request names.
	private func renewSecrets() throws {
		for path in [scene.session, scene.network] {
			let file = try XCTUnwrap(FileHandle(forWritingAtPath: path))
			try file.truncate(atOffset: 0); try file.close()
		}
	}
}
#endif
