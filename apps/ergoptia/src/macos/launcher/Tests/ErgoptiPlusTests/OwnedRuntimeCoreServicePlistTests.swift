// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeCoreServicePlistTests.swift

// ==============================================================================
// MODULE: Owned Runtime Core Service Plist Tests
// DESCRIPTION:
// The Core's service file is held by its folder and its number together, with
// what launchctl printed of its job: another file under the same name or the
// same number is not it, and every number is given back or told.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCoreServicePlistTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private typealias ServiceFile = OwnedRuntimeCoreServicePlist
	private var folder: URL!
	private var file: URL { folder.appendingPathComponent("held/service.plist") }
	private var other: URL { folder.appendingPathComponent("other/service.plist") }

	override func setUpWithError() throws {
		folder = try OwnedRuntimeFixtureDirectory.create()
		for place in [file, other] {
			try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: false)
			try write(place)
		}
	}
	override func tearDownWithError() throws { if let folder { try FileManager.default.removeItem(at: folder) } }
	private func write(_ place: URL, _ text: String = "service") throws {
		try Data(text.utf8).write(to: place)
		XCTAssertEqual(chmod(place.path, 0o644), 0)
	}
	private func number(_ held: ServiceFile, _ path: MirrorPath, _ rest: MirrorPath...) throws -> Int32 {
		let first = try XCTUnwrap(Mirror(reflecting: held).descendant(path))
		return try XCTUnwrap(rest.reduce(first as Any?) { value, step in value.flatMap { Mirror(reflecting: $0).descendant(step) } } as? Int32)
	}
	private func put(_ path: String, under number: Int32) {
		let opened = Darwin.open(path, O_RDONLY)
		XCTAssertGreaterThanOrEqual(opened, 0)
		XCTAssertEqual(Darwin.dup2(opened, number), number)
		Darwin.close(opened)
	}
	private func assertRefused(_ expected: OwnedRuntimeInstallFailure, _ name: String, line: UInt = #line, _ body: () throws -> Void) {
		XCTAssertThrowsError(try body(), name, line: line) { XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, expected, name, line: line) }
	}

	func testAnotherFileUnderItsNameOrItsNumberIsNotTheOneRead() throws {
		var held = try ServiceFile.fixture(file: file)
		put(other.deletingLastPathComponent().path, under: try number(held, "parentDescriptor"))
		assertRefused(.protection, "its name leads to another file") { try held.verify() }
		put(other.path, under: try number(held, "descriptor"))
		assertRefused(.protection, "name and number agree on a file that was never read") { try held.verify() }
		XCTAssertTrue(held.retire())
		// Two files the system stamped alike, when its clock allows it: only their numbers on the disk differ.
		for _ in 0..<200 {
			for place in [file, other] { XCTAssertEqual(unlink(place.path), 0) }
			for place in [file, other] {
				let made = Darwin.open(place.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
				XCTAssertEqual(Darwin.write(made, "service", 7), 7)
				Darwin.close(made)
			}
			var stamps = [stat(), stat()]
			XCTAssertEqual(lstat(file.path, &stamps[0]), 0)
			XCTAssertEqual(lstat(other.path, &stamps[1]), 0)
			let alike = stamps[0].st_ctimespec.tv_nsec == stamps[1].st_ctimespec.tv_nsec && stamps[0].st_mtimespec.tv_nsec == stamps[1].st_mtimespec.tv_nsec
			held = try ServiceFile.fixture(file: file)
			put(other.deletingLastPathComponent().path, under: try number(held, "parentDescriptor"))
			put(other.path, under: try number(held, "descriptor"))
			assertRefused(.protection, "alike: \(alike)") { try held.verify() }
			if alike { break }
		}
	}

	func testAFolderOpenedToOthersIsNoPlaceForIt() throws {
		let held = try ServiceFile.fixture(file: file), place = file.deletingLastPathComponent().path
		XCTAssertEqual(chmod(place, 0o777), 0)
		XCTAssertThrowsError(try held.verify())
		XCTAssertEqual(chmod(place, 0o755), 0)
		XCTAssertNoThrow(try held.verify())
	}

	func testAFileWithTwoNamesIsNotHeld() throws {
		XCTAssertEqual(link(file.path, file.path + "-second"), 0)
		assertRefused(.protection, "two names") { _ = try ServiceFile.fixture(file: file) }
	}

	func testWhatLiesBesideItIsNotLookedAt() throws {
		XCTAssertEqual(mkfifo(file.path + "-pipe", 0o666), 0)
		XCTAssertNoThrow(try ServiceFile.fixture(file: file))
	}

	/// A file written through memory keeps its dates until the system saves it: only its bytes tell.
	func testAFileWrittenThroughMemoryIsNotTheOneRead() throws {
		let opened = Darwin.open(file.path, O_RDWR)
		defer { Darwin.close(opened) }
		let memory = mmap(nil, 7, PROT_READ | PROT_WRITE, MAP_SHARED, opened, 0)
		XCTAssertNotEqual(memory, MAP_FAILED)
		defer { munmap(memory, 7) }
		let bytes = try XCTUnwrap(memory).assumingMemoryBound(to: UInt8.self)
		bytes[0] = 83
		let held = try ServiceFile.fixture(file: file)
		XCTAssertNoThrow(try held.verify())
		bytes[0] = 84
		XCTAssertThrowsError(try held.verify())
	}

	func testANumberThatCannotBeGivenBackIsTold() throws {
		let paths: [(String, (ServiceFile) throws -> Int32)] = [
			("the file", { try self.number($0, "descriptor") }), ("its folder", { try self.number($0, "parentDescriptor") }),
			("a folder above", { try self.number($0, "parent", "ancestors", 0) }),
		]
		for (name, find) in paths {
			let held = try ServiceFile.fixture(file: file)
			XCTAssertEqual(Darwin.close(try find(held)), 0)
			XCTAssertFalse(held.retire(), name)
			XCTAssertFalse(held.retire(), "\(name): it stays told")
		}
	}

	/// Its number may be the smallest one: it is held, and closed when the file is refused.
	func testAFileNumberedZeroIsHeldAndGivenBack() throws {
		// A deep folder takes long enough to look at for standard input to be closed meanwhile.
		let deep = (0..<90).reduce(folder!) { place, _ in place.appendingPathComponent("d") }
		try FileManager.default.createDirectory(at: deep, withIntermediateDirectories: true)
		let good = deep.appendingPathComponent("good"), empty = deep.appendingPathComponent("empty")
		try write(good); try write(empty, "")
		var wanted = stat()
		XCTAssertEqual(lstat(deep.path, &wanted), 0)
		let saved = Darwin.dup(STDIN_FILENO)
		XCTAssertGreaterThan(saved, STDERR_FILENO)
		defer { Darwin.dup2(saved, STDIN_FILENO); Darwin.close(saved) }
		var landed = 0
		for _ in 0..<150 where landed < 3 {
			Darwin.dup2(saved, STDIN_FILENO)
			var held = try closingInput(onceOpen: wanted) { try ServiceFile.fixture(file: good) }
			if try number(held, "descriptor") == STDIN_FILENO { landed += 1 }
			XCTAssertTrue(held.retire())
			Darwin.dup2(saved, STDIN_FILENO)
			assertRefused(.source, "an empty file") { held = try closingInput(onceOpen: wanted) { try ServiceFile.fixture(file: empty) } }
			XCTAssertEqual(fcntl(STDIN_FILENO, F_GETFD), -1, "nothing stays open under that number")
		}
		XCTAssertGreaterThan(landed, 0)
	}
	/// Runs the body while another thread closes standard input as soon as this folder is open.
	private func closingInput<T>(onceOpen wanted: stat, _ body: () throws -> T) throws -> T {
		let ready = DispatchSemaphore(value: 0), done = DispatchSemaphore(value: 0), over = NSLock()
		over.lock()
		// Some ninety folders above it are open first, beside what earlier tests of this process still hold.
		let numbers = Int32(80)..<Int32(130 + openFileCount())
		Thread.detachNewThread {
			ready.signal()
			var closed = false
			while !over.try() {
				let found = numbers.contains { number in
					var value = stat()
					return fstat(number, &value) == 0 && value.st_ino == wanted.st_ino && value.st_dev == wanted.st_dev
				}
				if found { closed = true; Darwin.close(STDIN_FILENO); over.lock(); break }
			}
			over.unlock()
			if !closed { Darwin.close(STDIN_FILENO) }
			done.signal()
		}
		ready.wait()
		defer { over.unlock(); done.wait() }
		return try body()
	}

	// ==========================================
	// ===== 1.1) The job's description =========
	// ==========================================

	func testABlockBeforeTheArgumentsIsNotAnArgument() {
		let described = OwnedRuntimeHelperFixture.description(of: 4321)
		let before = described.replacingOccurrences(of: "\targuments = {", with: "\tenvironment = {\n\t\tPATH => /bin\n\t}\n\targuments = {")
		XCTAssertNotEqual(before, described)
		XCTAssertEqual(OwnedRuntimeCoreServiceOwner.fixtureJobPID(before), 4321)
		XCTAssertNil(OwnedRuntimeCoreServiceOwner.fixtureJobPID(described.replacingOccurrences(of: "\tstate", with: "\tnote = a\0b\n\tstate")))
	}
#endif
}
