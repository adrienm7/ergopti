// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstallOwnerEdgeTests.swift

// ==============================================================================
// MODULE: Owned Runtime Install Owner Edge Tests
// DESCRIPTION:
// The last byte, the last command and the last look of a program's check before
// it is published with the administrator's rights.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstallOwnerEdgeTests: XCTestCase {
	private typealias Image = OwnedRuntimeImageFixture
	private let system = OwnedRuntimeInstallOwner.Signatures()

	private func accepts(_ change: (inout Image) -> Void) -> Bool {
		var image = Image()
		change(&image)
		return OwnedRuntimeInstallOwner.systemClosedExecutableForInstaller(image.data())
	}

	/// The first program states a size that ends one word before its commands do: the file goes on behind it.
	func testCommandsOneWordLongerThanTheirProgramAreRefused() {
		let commands = UInt64(Image.ordinary.reduce(0) { $0 + 8 + $1.body.count })
		XCTAssertTrue(accepts { $0.place = { $0 == 0 ? ($1, 32 + commands) : ($1, $2) } }, "exactly its commands")
		XCTAssertFalse(accepts { $0.place = { $0 == 0 ? ($1, 32 + commands - 8) : ($1, $2) } })
	}

	/// The last command of the file states one word more than the file has: nothing is read there.
	func testACommandOneWordLongerThanTheFileIsRefused() {
		for extra: UInt32 in [0, 8] {
			var library = Image.path(0xc, "/usr/lib/libz.1.dylib")
			library.statedLength = UInt32(8 + library.body.count) + extra
			let accepted = accepts {
				$0.slices[1].commands.append(library)
				$0.slices[1].statedBytes = UInt32($0.slices[1].commands.reduce(0) { $0 + 8 + $1.body.count })
				$0.slices[1].payload = Data()
			}
			XCTAssertEqual(accepted, extra == 0, "\(extra) bytes more")
		}
	}

	func testAnAbsentFileHasNeitherNameNorSigner() throws {
		let folder = try OwnedRuntimeFixtureDirectory.create()
		defer { XCTAssertNoThrow(try FileManager.default.removeItem(at: folder)) }
		let absent = folder.appendingPathComponent("absent")
		XCTAssertFalse(system.strictlyNamed(absent, Identifiers.SigningIds.remapCore))
		XCTAssertNil(system.leaf(absent, Identifiers.SigningIds.remapCore))
	}
}
