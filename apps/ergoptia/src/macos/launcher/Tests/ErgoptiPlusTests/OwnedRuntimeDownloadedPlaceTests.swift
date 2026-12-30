// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeDownloadedPlaceTests.swift

// ==============================================================================
// MODULE: Owned Runtime Downloaded Place Tests
// DESCRIPTION:
// Where the kept downloads are looked for: below the account's own home folder,
// a plain absolute path of one line, and under the manifest of the Lua this very
// launcher runs. Every refused place below really holds the file it names.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeDownloadedPlaceTests: XCTestCase {
	private typealias Helper = OwnedRuntimeDownloadedHelper
	private let digest = String(repeating: "0123456789abcdef", count: 4)
	private let relative = OwnedRuntimeDownloadedHelper.artifactHomeRelative + "/VirtualHIDDevice/6.0/driver.pkg"
	private var folder: URL!

	override func setUpWithError() throws { folder = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws { if let folder { try FileManager.default.removeItem(at: folder) } }

	private func manifest() throws -> Data {
		try JSONSerialization.data(withJSONObject: [
			"virtual_hid_device": ["version": "6.0", "file_name": "driver.pkg", "sha256": digest, "team_identifier": "TEAM123456"],
			"runtime": ["version": "1.0", "file_name": "a", "source_url": "b", "sha256": digest, "size": 1],
		] as [String: Any])
	}
	/// A home folder of this name that keeps the driver package.
	private func home(_ name: String) throws -> String {
		let place = folder.path + "/" + name
		let package = place + "/" + relative
		try FileManager.default.createDirectory(atPath: (package as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		XCTAssertTrue(FileManager.default.createFile(atPath: package, contents: Data("p".utf8)))
		return place
	}

	func testTheDriverPackageIsKeptUnderAPlainHomeFolderOnly() throws {
		let plain = try home("someone"), lines = try home("some\none")
		XCTAssertEqual(try Helper.driverPackage(manifest: manifest(), home: plain)?.path, plain + "/" + relative)
		XCTAssertNil(try Helper.driverPackage(manifest: manifest(), home: lines), "a home folder over two lines")
		// Without the refusal, each of these names a file that is there: a path is read up to its first zero, and Linux's
		// Foundation writes a zero as %00.
		_ = try home("someone%00")
		for place in [plain + "/" + relative, plain] {
			XCTAssertNil(try Helper.driverPackage(manifest: manifest(), home: place + "\0"), "a zero in the path")
		}
		let former = FileManager.default.currentDirectoryPath
		XCTAssertTrue(FileManager.default.changeCurrentDirectoryPath(folder.path))
		defer { XCTAssertTrue(FileManager.default.changeCurrentDirectoryPath(former)) }
		XCTAssertNil(try Helper.driverPackage(manifest: manifest(), home: "someone"), "a place that depends on where the launcher was started")
	}

	func testAFolderInPlaceOfTheDriverPackageIsNotOne() throws {
		let place = try home("someone"), package = place + "/" + relative
		try FileManager.default.removeItem(atPath: package)
		try FileManager.default.createDirectory(atPath: package, withIntermediateDirectories: false)
		XCTAssertNil(try Helper.driverPackage(manifest: manifest(), home: place))
	}

	/// The request names the download of the running launcher's own manifest and of the account of its user.
	/// A test program that Xcode installed cannot be given a manifest; there the answer is that none is readable.
	func testTheRunningLauncherReadsItsOwnManifestAndItsUsersAccount() throws {
		let bundle = OwnedRuntimePublisherIdentity.Surroundings().bundle().path
		let resources = bundle + "/Contents/Resources/" + LuaSourceSelection.driverSubpath
		let place = resources + "/" + Helper.manifestRelative
		XCTAssertFalse(FileManager.default.fileExists(atPath: place))
		let above = bundle + "/Contents", made = !FileManager.default.fileExists(atPath: above)
		defer { if made { try? FileManager.default.removeItem(atPath: above) } }
		try? FileManager.default.createDirectory(atPath: (place as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		let given = (try? manifest().write(to: URL(fileURLWithPath: place))) != nil
		let account = try XCTUnwrap(getpwuid(getuid()))
		let home = String(cString: account.pointee.pw_dir)
		func refusal(_ result: Result<URL, Helper.Refusal>) -> Helper.Refusal? {
			if case .failure(let refusal) = result { return refusal }
			return nil
		}
		XCTAssertEqual(refusal(Helper.current()), refusal(Helper.locate(configDir: resources, home: home)))
		XCTAssertEqual(refusal(Helper.current()) == .manifestUnreadable, !given)
		XCTAssertEqual(Helper.currentDriverPackage(), given ? Helper.driverPackage(manifest: try manifest(), home: home) : nil)
	}

	/// The same request for a user whose home folder keeps the package, which only a room can give without touching the
	/// real one: the running launcher's own manifest and its user's account lead to that file.
	func testTheRunningLauncherFindsThePackageItsUserKeeps() throws {
		let manifest = try manifest()
		try AdministratorRoom.run { room in
			let home = "/home/someone", package = home + "/" + self.relative
			let place = OwnedRuntimePublisherIdentity.Surroundings().bundle().path + "/Contents/Resources/" + LuaSourceSelection.driverSubpath
				+ "/" + Helper.manifestRelative
			for file in ["/etc/passwd", package, place] {
				try FileManager.default.createDirectory(atPath: (file as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
			}
			try Data("someone:x:0:0::\(home):/bin/sh\n".utf8).write(to: URL(fileURLWithPath: "/etc/passwd"))
			try Data("p".utf8).write(to: URL(fileURLWithPath: package))
			try manifest.write(to: URL(fileURLWithPath: place))
			room.equal(Helper.currentDriverPackage(), .init(path: package, sha256: self.digest, team: "TEAM123456"), "the package")
		}
	}

	/// A complete download, but for the receipt: a pipe that someone holds, with the very words that are expected.
	/// - Returns: The refusal of the download, or nil when it was taken.
	private func refusalOfPipedReceipt() throws -> Helper.Refusal? {
		let home = try OwnedRuntimeFixtureDirectory.create(), pin = Helper.Pin(version: "1.0", sha256: digest)
		defer { try? FileManager.default.removeItem(at: home) }
		let kept = home.appendingPathComponent(Helper.artifactHomeRelative).appendingPathComponent(pin.version)
		try FileManager.default.createDirectory(at: kept.appendingPathComponent("payload/\(Helper.helperName)"), withIntermediateDirectories: true)
		let place = kept.appendingPathComponent("receipt").path
		guard mkfifo(place, 0o600) == 0 else { throw POSIXError(.EIO) }
		let pipe = Darwin.open(place, O_RDWR | O_CLOEXEC), words = Data((digest + "\n").utf8)
		defer { Darwin.close(pipe) }
		guard words.withUnsafeBytes({ Darwin.write(pipe, $0.baseAddress, $0.count) }) == words.count else { throw POSIXError(.EIO) }
		guard case .failure(let refusal) = Helper.locate(pin: pin, home: home.path) else { return nil }
		return refusal
	}

	/// Another program could change its words at any moment: a pipe is no receipt.
	func testAPipeIsNoReceipt() throws { XCTAssertEqual(try refusalOfPipedReceipt(), .receiptMismatch) }

	/// The same on Linux, once a pipe says there what it says on a Mac: its size is what waits in it.
	func testAPipeThatSaysItsSizeIsNoReceipt() throws {
		let size = digest.utf8.count + 1
		try AdministratorRoom.run(as: .sameUser) { room in
			room.answers([.fstat]) { _, arguments in
				guard let answer = UnsafeMutablePointer<stat>(bitPattern: arguments[1]) else { return .usual }
				guard fstat(Int32(arguments[0]), answer) == 0 else { return .fails(errno) }
				if answer.pointee.st_mode & mode_t(S_IFMT) == mode_t(S_IFIFO) { answer.pointee.st_size = off_t(size) }
				return .gives(0)
			}
			room.equal(try self.refusalOfPipedReceipt(), .receiptMismatch, "a pipe")
		}
	}
}
