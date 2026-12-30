// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeProvisionOtherVolumeTests.swift

// ==============================================================================
// MODULE: Owned Runtime Provision Other Volume Tests
// DESCRIPTION:
// A file's number names it on its own volume only. The files of a start are
// exchanged for ones of the same number on another volume, which no look may take
// for the helper's own. Linux only: a Mac numbers its files as it likes.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeProvisionOtherVolumeTests: XCTestCase {
	private typealias Scene = OwnedRuntimeProvisionScene
	private var scene: Scene!
	private var elsewhere: [String] = []

	override func setUpWithError() throws { scene = try Scene() }
	override func tearDownWithError() throws {
		elsewhere.forEach { try? FileManager.default.removeItem(atPath: $0) }
		try scene?.remove(); scene = nil
	}
	private func assertRefuses(_ expected: OwnedRuntimeInstallFailure, _ name: String = "", line: UInt = #line, _ body: () throws -> Void) {
		XCTAssertThrowsError(try body(), name, line: line) { XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, expected, name, line: line) }
	}

	/// Puts this place under a number the process holds, as another program of the helper could by mistake.
	private func put(_ place: String, under number: Int32) {
		let opened = Darwin.open(place, O_RDONLY | O_CLOEXEC)
		XCTAssertGreaterThanOrEqual(opened, 0, place)
		XCTAssertEqual(Darwin.dup2(opened, number), number)
		Darwin.close(opened)
	}

	func testAFileOfTheSameNumberOnAnotherVolumeIsNotTheCustodys() throws {
		let custody = try scene.open()
		try custody.prepare()
		// The folders come first: the numbers of the files made after them may only rise.
		elsewhere = ["ledger", "service"].map { "/dev/shm/" + $0 + "-" + UUID().uuidString }
		#if os(Linux)
		for folder in elsewhere { try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: false) }
		#endif
		for (place, name, folder) in [(scene.ledger, "ledger", "ledgerDirectory"), (scene.plist, "file", "plistDirectory")] {
			let twin = try OtherVolumeFile.sameNumber(as: place.path, contents: try Data(contentsOf: place)), other = elsewhere.removeFirst()
			elsewhere.append(other)
			XCTAssertEqual(Darwin.rename(twin, other + "/" + place.lastPathComponent), 0)
			let held = try heldDescriptor(name, of: custody), directory = try heldDescriptor(folder, of: custody)
			XCTAssertTrue(custody.current())
			put(other, under: directory)
			XCTAssertFalse(custody.current(), "\(name): the name leads to another volume")
			put(other + "/" + place.lastPathComponent, under: held)
			XCTAssertFalse(custody.current(), "\(name): both are of another volume")
			put(place.path, under: held)
			put(place.deletingLastPathComponent().path, under: directory)
			XCTAssertTrue(custody.current(), "\(name): as before")
		}
	}

	func testADataFolderOfTheSameNumberOnAnotherVolumeReceivesNothing() throws {
		#if os(Linux)
		scene.fixture.instead = { $0[0] == "bootstrap" ? .init(status: 5, bytes: Data()) : nil }
		let owner = try XCTUnwrap(scene.owner), data = scene.fixture.support.appendingPathComponent("RemapRuntime")
		var other: String?
		scene.watch { _ in
			guard other == nil, let number = descriptorNumbers(of: data).first else { return }
			var wanted = stat(), made = stat()
			XCTAssertEqual(stat(data.path, &wanted), 0)
			let place = "/dev/shm/" + UUID().uuidString
			repeat {
				Darwin.rmdir(place)
				guard Darwin.mkdir(place, 0o755) == 0, stat(place, &made) == 0, made.st_ino <= wanted.st_ino else { throw POSIXError(.ERANGE) }
			} while made.st_ino != wanted.st_ino
			XCTAssertNotEqual(made.st_dev, wanted.st_dev)
			other = place
			self.elsewhere.append(place)
			self.put(place, under: number)
		}
		assertRefuses(.mutated) { try offMainThread { _ = try owner.provisionAndStartCore() } }
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: try XCTUnwrap(other)), [])
		#else
		throw XCTSkip("only the memory disks of Linux number their files from one upwards")
		#endif
	}
}
#endif
