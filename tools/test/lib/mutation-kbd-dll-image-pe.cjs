// tools/test/lib/mutation-kbd-dll-image-pe.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Layout DLL Image Test Parser
 * DESCRIPTION:
 * The tests' own reading of a layout DLL file, written from the PE/COFF
 * specification and sharing nothing with reader.cjs: header fields, sections,
 * address to file offset, table pointer slots, and the version resource strings.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

/** A parsed copy of an image; `bytes` is a Buffer the test may alter. */
function open(image) {
	const bytes = Buffer.from(image);
	const u16 = (at) => bytes.readUInt16LE(at);
	const u32 = (at) => bytes.readUInt32LE(at);
	const pe = u32(0x3c);
	const opt = pe + 24;
	const plus = u16(opt) === 0x20b;
	const table = opt + u16(pe + 20);
	const sections = Array.from({ length: u16(pe + 6) }, (_, i) => {
		const at = table + 40 * i;
		return {
			at,
			name: bytes.toString('latin1', at, at + 8).replace(/\0+$/, ''),
			vsize: u32(at + 8),
			rva: u32(at + 12),
			rawSize: u32(at + 16),
			raw: u32(at + 20),
			flags: u32(at + 36)
		};
	});
	const offset = (rva) => {
		const s = sections.find((x) => rva >= x.rva && rva < x.rva + x.rawSize);
		assert.ok(s, `rva 0x${rva.toString(16)} is in a section`);
		return s.raw + rva - s.rva;
	};
	const dirs = opt + (plus ? 112 : 96);
	return {
		bytes,
		pe,
		opt,
		plus,
		dirs,
		sections,
		offset,
		u16,
		u32,
		machine: u16(pe + 4),
		imageBase: plus ? bytes.readBigUInt64LE(opt + 24) : BigInt(u32(opt + 28)),
		dir: (i) => ({ rva: u32(dirs + 8 * i), size: u32(dirs + 8 * i + 4) })
	};
}

/** The bytes of one resource leaf, found by its type id in the root directory. */
function resourceData(image, type) {
	const pe = open(image);
	const root = pe.offset(pe.dir(2).rva);
	const count = pe.u16(root + 14);
	let at = root;
	for (let i = 0; i < count; i++) {
		if (pe.u32(root + 16 + 8 * i) !== type) continue;
		at = root + (pe.u32(root + 20 + 8 * i) & 0x7fffffff);
		at = root + (pe.u32(at + 20) & 0x7fffffff);
		const entry = root + pe.u32(at + 20);
		const start = pe.offset(pe.u32(entry));
		return pe.bytes.subarray(start, start + pe.u32(entry + 4));
	}
	return assert.fail(`no resource of type ${type}`);
}

const utf16 = (bytes, at) => {
	let end = at;
	while (bytes.readUInt16LE(end)) end += 2;
	return bytes.toString('utf16le', at, end);
};

/** The strings of the version resource's string table, by key. */
function versionStrings(image) {
	const data = resourceData(image, 16);
	const strings = {};
	const walk = (at, depth) => {
		const length = data.readUInt16LE(at);
		const valueLength = data.readUInt16LE(at + 2);
		const key = utf16(data, at + 6);
		let next = at + Math.ceil((6 + 2 * (key.length + 1)) / 4) * 4;
		if (depth === 3) {
			strings[key] = utf16(data, next);
			return;
		}
		if (depth === 0) next += valueLength;
		for (next = Math.ceil(next / 4) * 4; next < at + length; ) {
			const size = data.readUInt16LE(next);
			if (depth > 0 || utf16(data, next + 6) === 'StringFileInfo') walk(next, depth + 1);
			next += Math.ceil(size / 4) * 4;
		}
	};
	walk(0, 0);
	return strings;
}

module.exports = { open, resourceData, versionStrings };
