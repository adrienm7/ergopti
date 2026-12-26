// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedCertificateRefusalEdgeTests.swift

// ==============================================================================
// MODULE: Managed Certificate Refusal Edge Tests
// DESCRIPTION:
// The unusual files and folders of extra authorities: a certificate without its
// opening line, a pipe that already holds one, folders that look like nothing,
// and a process whose standard input was closed.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedCertificateRefusalEdgeTests: XCTestCase {
	private var folder: URL!
	private let good = "-----BEGIN CERTIFICATE-----\nYQ==\n-----END CERTIFICATE-----\n"

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("authority-edges-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func write(_ name: String, _ text: String) throws -> String {
		let path = folder.path + "/" + name
		try Data(text.utf8).write(to: URL(fileURLWithPath: path))
		return path
	}

	private func makeFolder(_ name: String) throws -> String {
		let path = folder.path + "/" + name
		try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: false)
		return path
	}

	private func load(file: String? = nil, folders: String? = nil) throws -> [String] {
		var environment: [String: String] = [:]
		environment["SSL_CERT_FILE"] = file
		environment["SSL_CERT_DIR"] = folders
		return try ManagedCertificateAuthorities.load(environment: environment) { String(decoding: $0, as: UTF8.self) }
	}

	func testAnyOtherFirstLineOfTheSameLengthIsNotACertificate() throws {
		let opening = "-----BEGIN CERTIFICATE-----"
		let other = String(repeating: "x", count: opening.count)
		let file = try write("one.pem", good.replacingOccurrences(of: opening, with: other))
		XCTAssertThrowsError(try load(file: file))
	}

	func testAPipeThatAlreadyHoldsACertificateIsRefused() throws {
		let path = folder.path + "/pipe"
		XCTAssertEqual(mkfifo(path, 0o600), 0)
		let writing = Darwin.open(path, O_RDWR | O_NONBLOCK)
		XCTAssertGreaterThanOrEqual(writing, 0)
		defer { Darwin.close(writing) }
		let count = good.utf8.count
		XCTAssertEqual(good.withCString { Darwin.write(writing, $0, count) }, count)
		XCTAssertThrowsError(try load(file: path))
	}

	func testAFolderWhoseNameHoldsANulByteNamesNoFolder() throws {
		let file = try write("one.pem", good)
		let empty = try makeFolder("empty")
		XCTAssertThrowsError(try load(file: file, folders: empty + "\0"))
		XCTAssertThrowsError(try load(file: file, folders: empty + "\0tail"))
	}

	func testAFolderWhoseNameHoldsTheByteOneIsReadAsAnyOther() throws {
		let roots = try makeFolder("roots\u{1}")
		_ = try write("roots\u{1}/1.pem", good)
		XCTAssertEqual(try load(folders: roots), ["a"])
	}

	/// The bound on what is looked at counts the files already read.
	func testEntriesAfterAFileAreCountedTogetherWithIt() throws {
		let file = try write("one.pem", good)
		let roots = try makeFolder("roots")
		for index in 0..<ManagedNetworkBootstrapPolicy.maximumCertificateFiles { _ = try makeFolder("roots/\(index)") }
		XCTAssertThrowsError(try load(file: file, folders: roots), "one entry too many")
		try FileManager.default.removeItem(atPath: roots + "/0")
		XCTAssertEqual(try load(file: file, folders: roots), ["a"])
	}

	/// A service started without a standard input gets 0 for the first file it opens.
	func testAFileOpenedAsDescriptorZeroIsStillRead() throws {
		let file = try write("one.pem", good)
		let saved = dup(STDIN_FILENO)
		Darwin.close(STDIN_FILENO)
		let loaded = Result { try load(file: file) }
		if saved >= 0 {
			dup2(saved, STDIN_FILENO)
			Darwin.close(saved)
		}
		XCTAssertEqual(try loaded.get(), ["a"])
	}
}
