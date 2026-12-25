// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeImageShapeTests.swift

// ==============================================================================
// MODULE: Owned Runtime Image Shape Tests
// DESCRIPTION:
// A program is published with the administrator's rights only when it is built
// for both processors and loads nothing but the system's own libraries. Each
// field of such a program is made wrong in turn.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeImageShapeTests: XCTestCase {
	private typealias Image = OwnedRuntimeImageFixture

	private func accepts(_ change: (inout Image) -> Void) -> Bool {
		var image = Image()
		change(&image)
		return OwnedRuntimeInstallOwner.systemClosedExecutableForInstaller(image.data())
	}
	/// The program whose second slice holds one more command.
	private func acceptsCommand(_ command: Image.Command) -> Bool { accepts { $0.slices[1].commands.append(command) } }

	func testAProgramForBothProcessorsIsAcceptedInEveryByteOrder() {
		for little in [false, true] {
			for wide in [false, true] {
				for sliceLittle in [false, true] {
					XCTAssertTrue(accepts {
						$0.little = little; $0.wide = wide
						for index in 0..<2 {
							$0.slices[index].little = sliceLittle
							$0.slices[index].commands = [Image.Command(code: 0x19),
								Image.path(0xc, "/usr/lib/libobjc.A.dylib", little: sliceLittle),
								Image.path(0xe, "/usr/lib/dyld", little: sliceLittle)]
						}
					}, "\(little) \(wide) \(sliceLittle)")
				}
			}
		}
		XCTAssertTrue(accepts { $0.slices.reverse() })
		XCTAssertTrue(accepts { $0.gap = 16 }, "a gap between the two is allowed")
	}

	func testTheTwoKindsOfImageAreNeverTakenForEachOther() {
		var image = Image()
		XCTAssertFalse(OwnedRuntimeInstallOwner.systemClosedBundleForInstalledSource(image.data()))
		image.slices[0].type = 8
		XCTAssertFalse(OwnedRuntimeInstallOwner.systemClosedBundleForInstalledSource(image.data()))
		XCTAssertFalse(OwnedRuntimeInstallOwner.systemClosedExecutableForInstaller(image.data()))
		image.slices[1].type = 8
		XCTAssertTrue(OwnedRuntimeInstallOwner.systemClosedBundleForInstalledSource(image.data()))
		XCTAssertFalse(OwnedRuntimeInstallOwner.systemClosedExecutableForInstaller(image.data()))
	}

	func testAFileForOtherProcessorsOrOfAnotherFormatIsRefused() {
		let changes: [(String, (inout Image) -> Void)] = [
			("another format", { $0.magic = 0xcafe_babd }),
			("one program only", { $0.statedSlices = 1 }),
			("three programs", { $0.statedSlices = 3 }),
			("the same processor twice", { $0.slices[1].cpu = Image.intel }),
			("a 32-bit processor", { $0.slices[0].cpu = 7 }),
			("a slice of another format", { $0.slices[1].magic = 0xfeed_face }),
		]
		for (name, change) in changes { XCTAssertFalse(accepts(change), name) }
		// The table says one processor and the program itself says the other.
		var swapped = Image().data()
		swapped.replaceSubrange(8..<12, with: Image.word(Image.apple, false))
		swapped.replaceSubrange(28..<32, with: Image.word(Image.intel, false))
		XCTAssertFalse(OwnedRuntimeInstallOwner.systemClosedExecutableForInstaller(swapped))
	}

	func testAFileCutAnywhereIsRefused() {
		for wide in [false, true] {
			var image = Image()
			image.wide = wide
			let whole = image.data()
			for length in 0..<whole.count {
				XCTAssertFalse(OwnedRuntimeInstallOwner.systemClosedExecutableForInstaller(whole.prefix(length)), "\(wide) \(length)")
			}
		}
	}

	func testEachProgramLiesInTheFileAfterTheTableAndApart() {
		for wide in [false, true] {
			func placed(_ place: @escaping (Int, UInt64, UInt64) -> (UInt64, UInt64)) -> Bool {
				accepts { $0.wide = wide; $0.place = place }
			}
			XCTAssertTrue(placed { ($1, $2) })
			XCTAssertFalse(placed { $0 == 1 ? ($1, $2 + 1) : ($1, $2) }, "one byte past the end")
			XCTAssertFalse(placed { $0 == 0 ? ($1, $2 + 1) : ($1, $2) }, "over the next one")
			XCTAssertFalse(placed { $0 == 1 ? (1 << 31, $2) : ($1, $2) }, "after the end")
			XCTAssertFalse(placed { $0 == 0 ? ($1, 31) : ($1, $2) }, "shorter than its own table")
			XCTAssertFalse(placed { $0 == 0 ? (0, $2) : ($1, $2) }, "over the table")
		}
		XCTAssertFalse(accepts { $0.wide = true; $0.place = { $0 == 1 ? (UInt64.max, $2) : ($1, $2) } })
		XCTAssertFalse(accepts { $0.wide = true; $0.place = { $0 == 1 ? ($1, UInt64.max) : ($1, $2) } })
	}

	/// Two programs may touch the table's last byte, never cover it: each is moved whole to see the edge.
	func testAProgramStartsRightAfterTheTable() {
		let whole = Image().data(), header = 48
		XCTAssertTrue(OwnedRuntimeInstallOwner.systemClosedExecutableForInstaller(whole))
		XCTAssertEqual(whole[16..<20], Image.word(UInt32(header), false))
		var early = whole
		early.replaceSubrange(16..<20, with: Image.word(UInt32(header - 1), false))
		XCTAssertFalse(OwnedRuntimeInstallOwner.systemClosedExecutableForInstaller(early))
	}

	func testTheListOfCommandsIsBoundedAndExact() {
		let plain = Image.Command(code: 0x19)
		func commands(_ count: Int, _ change: (inout Image.Slice) -> Void = { _ in }) -> Bool {
			accepts { $0.slices[0].commands = Array(repeating: plain, count: count); change(&$0.slices[0]) }
		}
		XCTAssertTrue(commands(0))
		XCTAssertTrue(commands(128))
		XCTAssertFalse(commands(129))
		XCTAssertFalse(commands(2) { $0.statedCount = 1 }, "a command left over")
		XCTAssertFalse(commands(2) { $0.statedCount = 3; $0.payload = Data() }, "a command missing")
		XCTAssertFalse(commands(2) { $0.statedBytes = 24 }, "a command cut")
		XCTAssertFalse(commands(2) { $0.statedBytes = 40; $0.payload = Data(count: 64) }, "bytes left over")
		XCTAssertFalse(commands(2) { $0.statedBytes = 33; $0.payload = Data() }, "past the end of the program")
		XCTAssertTrue(commands(2) { $0.payload = Data() }, "a program made of commands alone")
		let large = Image.Command(code: 0x19, body: Data(count: 65_528))
		XCTAssertTrue(accepts { $0.slices[0].commands = [large] })
		XCTAssertFalse(accepts { $0.slices[0].commands = [large, Image.Command(code: 0x19, body: Data())] })
		for (length, accepted) in [(0, false), (4, false), (8, true), (12, false), (16, false)] {
			XCTAssertEqual(acceptsCommand(Image.Command(code: 0x19, body: Data(), statedLength: UInt32(length))), accepted, "\(length)")
		}
		XCTAssertFalse(acceptsCommand(Image.Command(code: 0x19, body: Data(count: 4))), "not a whole number of words")
	}

	func testOnlyKnownCommandsAreAccepted() {
		for code: UInt32 in [0x19, 0x2, 0xb, 0x1b, 0x1d, 0x26, 0x29, 0x32, 0x24, 0x8000_0022, 0x22, 0x8000_0028,
							 0x8000_0033, 0x8000_0034, 0x1a, 0x16, 0x2a, 0x2b] {
			XCTAssertTrue(acceptsCommand(Image.Command(code: code)), String(code, radix: 16))
		}
		// 0x27 sets the loader's environment; 0x4 and 0x5 start a thread; 0x21 marks an encrypted part.
		for code: UInt32 in [0x27, 0x4, 0x5, 0x21, 0xd, 0xf, 0, 0x8000_0019, 0xffff_ffff] {
			XCTAssertFalse(acceptsCommand(Image.Command(code: code, body: Data(count: 32))), String(code, radix: 16))
		}
	}

	func testEveryLibraryComesFromTheSystem() {
		for code: UInt32 in [0xc, 0x8000_0018, 0x8000_001f, 0x8000_0023, 0x20] {
			for path in ["/usr/lib/libz.1.dylib", "/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit"] {
				XCTAssertTrue(acceptsCommand(Image.path(code, path)), path)
			}
			for path in ["", "libz.dylib", "@rpath/libz.dylib", "@executable_path/../x.dylib", "/usr/local/lib/x.dylib", "/usr/lib",
						 "/System/Library/PrivateFrameworks/X.framework/X", "/usr/lib/../../tmp/x.dylib", "/usr/lib/./x.dylib",
						 "/usr/lib//x.dylib", "/tmp/usr/lib/x.dylib"] {
				XCTAssertFalse(acceptsCommand(Image.path(code, path)), "\(String(code, radix: 16)) \(path)")
			}
		}
	}

	func testTheLoaderAndTheSearchedFoldersAreFixed() {
		XCTAssertTrue(acceptsCommand(Image.path(0xe, "/usr/lib/dyld")))
		for path in ["/usr/lib/dyld2", "/usr/lib/libz.dylib", "/tmp/dyld", ""] { XCTAssertFalse(acceptsCommand(Image.path(0xe, path)), path) }
		for path in ["/usr/lib/swift", "/System/Library/Frameworks"] { XCTAssertTrue(acceptsCommand(Image.path(0x8000_001c, path)), path) }
		for path in ["/usr/lib/", "/usr/lib/swift/x", "/usr/lib/libz.dylib", "@executable_path/../Frameworks",
					 "@loader_path", "/usr/lib/swift/..", "/usr/lib//swift"] {
			XCTAssertFalse(acceptsCommand(Image.path(0x8000_001c, path)), path)
		}
	}

	func testANameLiesInsideItsCommand() {
		let library = "/usr/lib/libz.1.dylib"
		XCTAssertFalse(acceptsCommand(Image.path(0xc, library, nameAt: 23)), "over the command's own fields")
		XCTAssertFalse(acceptsCommand(Image.path(0xc, library, nameAt: 48)), "after its end")
		XCTAssertFalse(acceptsCommand(Image.path(0xc, library, nameAt: 4096)))
		XCTAssertTrue(acceptsCommand(Image.path(0xc, "xxxxxxxx" + library, nameAt: 32)))
		XCTAssertFalse(acceptsCommand(Image.path(0xc, library, ended: false)), "without an end")
		XCTAssertFalse(acceptsCommand(Image.path(0xc, bytes: Data(library.utf8) + [0xff])), "not text")
		XCTAssertFalse(acceptsCommand(Image.path(0xe, "/usr/lib/dyld", nameAt: 11)))
		// The shortest command that can hold a name, and one that cannot.
		XCTAssertFalse(acceptsCommand(Image.Command(code: 0xc, body: Image.word(24, true) + Data(count: 4))))
		XCTAssertFalse(acceptsCommand(Image.Command(code: 0xe, body: Data())))
	}
}
