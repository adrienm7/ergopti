// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeImageFixture.swift

// ==============================================================================
// MODULE: Owned Runtime Image Fixture
// DESCRIPTION:
// The bytes of a small program built for both processors, field by field, so
// one field at a time can be wrong. Nothing here can run.
// ==============================================================================

import Foundation

struct OwnedRuntimeImageFixture {
	static let intel: UInt32 = 0x0100_0007, apple: UInt32 = 0x0100_000c

	struct Command {
		var code: UInt32
		var body = Data(count: 8)
		/// A smaller or larger length than the bytes that follow.
		var statedLength: UInt32?
	}
	struct Slice {
		var cpu: UInt32
		var type: UInt32 = 2
		var magic: UInt32 = 0xfeed_facf
		var little = true
		var commands: [Command]
		var statedCount: UInt32?
		var statedBytes: UInt32?
		/// Bytes after the commands: the program itself.
		var payload = Data("code".utf8)
	}

	var little = false
	var wide = false
	var magic: UInt32?
	var statedSlices: UInt32 = 2
	var slices = [Slice(cpu: intel, commands: OwnedRuntimeImageFixture.ordinary),
				  Slice(cpu: apple, commands: OwnedRuntimeImageFixture.ordinary)]
	/// Changes the place and the size written for one slice, never where it is.
	var place: (Int, UInt64, UInt64) -> (UInt64, UInt64) = { ($1, $2) }
	var gap = 0

	static let ordinary = [Command(code: 0x19), path(0xc, "/usr/lib/libSystem.B.dylib"), path(0xe, "/usr/lib/dyld")]

	/// A command naming a file: a library, the loader, or a folder searched for libraries.
	static func path(_ code: UInt32, _ text: String, nameAt: UInt32? = nil, ended: Bool = true, little: Bool = true) -> Command {
		path(code, bytes: Data(text.utf8), nameAt: nameAt, ended: ended, little: little)
	}
	static func path(_ code: UInt32, bytes: Data, nameAt: UInt32? = nil, ended: Bool = true, little: Bool = true) -> Command {
		let start = code == 0xe || code == 0x8000_001c ? 12 : 24
		var body = word(nameAt ?? UInt32(start), little)
		body.append(Data(count: start - 12))
		body.append(bytes)
		if ended { body.append(0) }
		while body.count % 8 != 0 { body.append(ended ? 0 : 0x78) }
		return Command(code: code, body: body)
	}

	static func word(_ value: UInt32, _ little: Bool) -> Data {
		withUnsafeBytes(of: little ? value.littleEndian : value.bigEndian) { Data($0) }
	}
	private static func double(_ value: UInt64, _ little: Bool) -> Data {
		withUnsafeBytes(of: little ? value.littleEndian : value.bigEndian) { Data($0) }
	}

	private static func bytes(of slice: Slice) -> Data {
		var commands = Data()
		for command in slice.commands {
			commands += word(command.code, slice.little)
			commands += word(command.statedLength ?? UInt32(8 + command.body.count), slice.little) + command.body
		}
		let fields: [UInt32] = [slice.magic, slice.cpu, 0, slice.type, slice.statedCount ?? UInt32(slice.commands.count),
								slice.statedBytes ?? UInt32(commands.count), 0, 0]
		var data = Data()
		for value in fields { data += word(value, slice.little) }
		return data + commands + slice.payload
	}

	func data() -> Data {
		let images = slices.map(Self.bytes)
		var header = Self.word(magic ?? (wide ? 0xcafe_babf : 0xcafe_babe), little) + Self.word(statedSlices, little)
		var offset = UInt64(8 + slices.count * (wide ? 32 : 20)), body = Data()
		for (index, image) in images.enumerated() {
			let (stated, size) = place(index, offset, UInt64(image.count))
			header += Self.word(slices[index].cpu, little) + Self.word(0, little)
			if wide { header += Self.double(stated, little) + Self.double(size, little) + Data(count: 8) }
			else { header += Self.word(UInt32(stated), little) + Self.word(UInt32(size), little) + Data(count: 4) }
			body += image + Data(count: gap)
			offset += UInt64(image.count + gap)
		}
		return header + body
	}
}
