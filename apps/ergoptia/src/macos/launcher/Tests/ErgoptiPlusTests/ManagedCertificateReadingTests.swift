// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedCertificateReadingTests.swift

// ==============================================================================
// MODULE: Managed Certificate Reading Tests
// DESCRIPTION:
// Which files of extra authorities a download accepts, with a decoder that
// keeps the bytes it was given in place of the system's: what the files hold is
// judged here, whether macOS trusts them belongs to the wire tests.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedCertificateReadingTests: XCTestCase {
	private typealias Authorities = ManagedCertificateAuthorities
	private var folder: URL!

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("authorities-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder.appendingPathComponent("roots"), withIntermediateDirectories: true)
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func pem(_ texts: String...) -> String {
		texts.map { "-----BEGIN CERTIFICATE-----\n\(Data($0.utf8).base64EncodedString())\n-----END CERTIFICATE-----\n" }.joined()
	}

	@discardableResult
	private func write(_ name: String, _ data: Data) throws -> String {
		let url = folder.appendingPathComponent(name)
		try data.write(to: url)
		return url.path
	}
	@discardableResult
	private func write(_ name: String, _ text: String) throws -> String { try write(name, Data(text.utf8)) }

	/// The texts of the certificates found; "refused" stands for one the system does not read.
	private func load(file: String? = nil, folders: String? = nil) throws -> [String] {
		var environment = ["OTHER": "/ignored"]
		environment["SSL_CERT_FILE"] = file
		environment["SSL_CERT_DIR"] = folders
		return try Authorities.load(environment: environment) {
			$0 == Data("refused".utf8) ? nil : String(decoding: $0, as: UTF8.self)
		}
	}

	private func assertRefused(file: String? = nil, folders: String? = nil, _ name: String = "", line: UInt = #line) {
		XCTAssertThrowsError(try load(file: file, folders: folders), name, line: line)
	}

	func testNoVariableNamesNoAuthority() throws {
		XCTAssertEqual(try load(), [])
		XCTAssertEqual(try load(file: "", folders: ""), [])
	}

	func testAFileThenEachFolderInTheOrderOfItsNames() throws {
		let file = try write("one.pem", "\n" + pem("a", "b") + "\n\n")
		try write("roots/2.pem", pem("d"))
		try write("roots/1.pem", pem("c"))
		try FileManager.default.createDirectory(at: folder.appendingPathComponent("roots/0"), withIntermediateDirectories: false)
		try FileManager.default.createDirectory(at: folder.appendingPathComponent("more"), withIntermediateDirectories: false)
		// Installed folders of authorities name each file a second time by its hash.
		XCTAssertEqual(symlink(file, folder.path + "/more/hash.0"), 0)
		XCTAssertEqual(try load(file: file), ["a", "b"])
		XCTAssertEqual(try load(folders: folder.path + "/roots"), ["c", "d"])
		XCTAssertEqual(try load(file: file, folders: folder.path + "/roots:" + folder.path + "/more"),
			["a", "b", "c", "d", "a", "b"])
	}

	func testATextThatHoldsAnythingElseIsRefused() throws {
		let good = pem("a")
		for text in ["", "\n", "text", good + "text", "text" + good, pem("refused"), good + pem("refused"),
					 good.replacingOccurrences(of: "END", with: "STOP"), good.replacingOccurrences(of: "YQ==", with: "%%"),
					 good.replacingOccurrences(of: "CERTIFICATE", with: "PRIVATE KEY")] {
			assertRefused(file: try write("one.pem", text), text)
		}
		assertRefused(file: try write("one.pem", Data([0xFF]) + Data(good.utf8)), "not UTF-8")
		XCTAssertEqual(try load(file: write("one.pem", good.replacingOccurrences(of: "YQ==", with: " Y\tQ\r\n= ="))), ["a"])
	}

	func testAPathThatIsNoReadableFileIsRefused() throws {
		let file = try write("one.pem", pem("a"))
		for path in [folder.path + "/absent", folder.path, file + "\0x"] { assertRefused(file: path, path.debugDescription) }
		XCTAssertEqual(mkfifo(folder.path + "/pipe", 0o600), 0)
		assertRefused(file: folder.path + "/pipe", "a pipe never blocks the download")
	}

	func testANamedFolderMustGiveAnAuthority() throws {
		let roots = folder.path + "/roots"
		assertRefused(folders: roots, "empty")
		XCTAssertEqual(symlink("absent", roots + "/broken"), 0)
		assertRefused(folders: roots, "a broken link")
		XCTAssertEqual(unlink(roots + "/broken"), 0)
		try write("roots/1.pem", pem("a"))
		for value in [":" + roots, roots + ":", roots + "::" + roots, roots + "\0", folder.path + "/absent"] {
			assertRefused(folders: value, value.debugDescription)
		}
		XCTAssertEqual(try load(folders: roots), ["a"])
	}

	func testTheFilesTogetherStayUnderTheirLimits() throws {
		let bytes = ManagedNetworkBootstrapPolicy.maximumCertificateBytes
		let count = ManagedNetworkBootstrapPolicy.maximumCertificateFiles
		let sized = { (size: Int) in Data((self.pem("a") + String(repeating: "\n", count: size - self.pem("a").utf8.count)).utf8) }
		XCTAssertEqual(try load(file: write("one.pem", sized(bytes))), ["a"])
		assertRefused(file: try write("one.pem", sized(bytes + 1)), "one byte too many")
		let half = try write("one.pem", sized(bytes / 2))
		try write("roots/half.pem", sized(bytes - bytes / 2))
		XCTAssertEqual(try load(file: half, folders: folder.path + "/roots"), ["a", "a"])
		try write("roots/half.pem", sized(bytes - bytes / 2 + 1))
		assertRefused(file: half, folders: folder.path + "/roots", "one byte too many together")

		try write("one.pem", pem("a"))
		for index in 1..<count { try write("roots/\(index).pem", pem("b")) }
		try write("roots/half.pem", pem("b"))
		XCTAssertEqual(try load(folders: folder.path + "/roots").count, count)
		assertRefused(file: folder.path + "/one.pem", folders: folder.path + "/roots", "one file too many")
		try FileManager.default.createDirectory(at: folder.appendingPathComponent("roots/more"), withIntermediateDirectories: false)
		assertRefused(folders: folder.path + "/roots", "one entry too many to look at")
	}

	func testEveryFileIsClosed() throws {
		let descriptor = nextFreeDescriptor()
		XCTAssertEqual(try load(file: write("one.pem", pem("a"))), ["a"])
		assertRefused(file: try write("one.pem", "text"))
		XCTAssertEqual(nextFreeDescriptor(), descriptor)
	}
}
