// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeImageBoundsTests.swift

// ==============================================================================
// MODULE: Owned Runtime Image Bounds Tests
// DESCRIPTION:
// The exact edges of a program's tables, where a byte more or less, or a field
// read from the wrong place, would publish what nobody checked, and the two
// inventory checks that run outside the build validator.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeImageBoundsTests: XCTestCase {
	private typealias Image = OwnedRuntimeImageFixture

	private func accepts(_ change: (inout Image) -> Void) -> Bool {
		var image = Image()
		change(&image)
		return OwnedRuntimeInstallOwner.systemClosedExecutableForInstaller(image.data())
	}

	func testAProgramMayEndExactlyWithItsLastCommand() {
		XCTAssertTrue(accepts {
			$0.slices[1].commands = [Image.Command(code: 0x19, body: Data())]
			$0.slices[1].payload = Data()
		})
		XCTAssertTrue(accepts { $0.slices[1].commands = []; $0.slices[1].payload = Data() }, "a header alone")
	}

	/// The upper half of a 64-bit place counts: the highest bit of it must not fall off.
	func testAPlaceBeyondTheFileIsRefusedInEveryBit() {
		let far: UInt64 = 1 << 63
		for little in [false, true] {
			XCTAssertTrue(accepts { $0.wide = true; $0.little = little })
			XCTAssertFalse(accepts { $0.wide = true; $0.little = little; $0.place = { ($1 + far, $2) } }, "place \(little)")
			XCTAssertFalse(accepts { $0.wide = true; $0.little = little; $0.place = { ($1, $2 + far) } }, "size \(little)")
		}
	}

	func testAnotherFormatIsRefusedInEitherByteOrder() {
		XCTAssertFalse(accepts { $0.slices[1].little = false; $0.slices[1].magic = 0xfeed_face
			$0.slices[1].commands = [Image.Command(code: 0x19)] })
	}

	func testCommandsNeverReachPastTheirOwnProgram() {
		XCTAssertFalse(accepts { $0.place = { $0 == 0 ? ($1, 40) : ($1, $2) } })
	}

	func testACommandWithoutALengthIsRefused() {
		XCTAssertFalse(accepts {
			$0.slices[1].commands = []
			$0.slices[1].statedCount = 1
			$0.slices[1].payload = Image.word(0x19, true) + Image.word(0, true) + Data(count: 8)
		})
	}

	func testALengthFarPastTheFileIsRefusedBeforeItsNameIsRead() {
		var library = Image.path(0xc, "/usr/lib/libz.1.dylib")
		library.statedLength = 0x10000
		XCTAssertFalse(accepts { $0.slices[1].commands.append(library) })
	}

	func testALibrarysNameNeverLiesInItsVersionFields() {
		var body = Image.word(12, true) + Data("/usr/lib/libz.1.dylib".utf8)
		body.append(Data(count: 40 - body.count))
		XCTAssertFalse(accepts { $0.slices[1].commands.append(Image.Command(code: 0xc, body: body)) })
	}

	/// The second program starts on the last word of the table, which the file otherwise leaves unused.
	func testAProgramNeverStartsInsideTheTable() {
		var whole = Image()
		whole.slices = [whole.slices[0]]
		let single = whole.data().dropFirst(8 + 20)
		func words(_ values: [UInt32]) -> Data { values.reduce(into: Data()) { $0 += Image.word($1, false) } }
		var data = words([0xcafe_babe, 2])
		data += words([Image.intel, 0, 76, UInt32(single.count), 0])
		data += words([Image.apple, 0, 44, 32, 0xfeed_facf])
		data += words([Image.apple, 0, 2, 0, 0, 0, 0])
		XCTAssertEqual(data.count, 76)
		XCTAssertFalse(OwnedRuntimeInstallOwner.systemClosedExecutableForInstaller(data + single))
	}

	private func folder(_ body: (URL) throws -> Void) throws {
		let folder = try OwnedRuntimeFixtureDirectory.create()
		defer { XCTAssertNoThrow(try FileManager.default.removeItem(at: folder)) }
		try body(folder)
	}

	func testAnInstalledRuntimeWithOtherFilesIsNotTheProducts() throws {
		try folder { folder in
			try Data().write(to: folder.appendingPathComponent("stranger"))
			XCTAssertThrowsError(try OwnedRuntimeInstallOwner.validateInstalledProductsForPeer(at: folder, leaf: Data())) {
				XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .signature)
			}
		}
	}

	func testAModuleChangedWhileItsSignatureIsReadIsRefused() throws {
		try folder { folder in
			var image = Image()
			for index in 0..<2 { image.slices[index].type = 8 }
			let module = folder.appendingPathComponent("installed_physical_source.so")
			try image.data().write(to: module)
			var signatures = OwnedRuntimeInstallOwner.Signatures()
			signatures.strictlyNamed = { _, _ in true }
			signatures.leaf = { _, _ in Data("signer".utf8) }
			func check() throws {
				try OwnedRuntimeInstallOwner.validateSignedInstalledSourceForBuild(at: module, leaf: Data("signer".utf8), signatures: signatures)
			}
			XCTAssertNoThrow(try check())
			signatures.leaf = { _, _ in
				XCTAssertTrue(FileManager.default.createFile(atPath: folder.appendingPathComponent("added").path, contents: nil))
				return Data("signer".utf8)
			}
			XCTAssertThrowsError(try check()) { XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .mutated) }
		}
	}
}
