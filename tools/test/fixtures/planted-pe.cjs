// tools/test/fixtures/planted-pe.cjs

/**
 * ==============================================================================
 * MODULE: Planted Windows Executable
 * DESCRIPTION:
 * A small ZIP bundle and a small PE image holding RCDATA resources, for the
 * tests of the executable surface gate.
 * ==============================================================================
 */

'use strict';

const zlib = require('node:zlib');

/** Builds a ZIP with one deflated member per entry. */
function zip(entries) {
	const locals = [];
	const centrals = [];
	let offset = 0;
	for (const [name, text] of entries) {
		const nameBytes = Buffer.from(name, 'utf8');
		const raw = Buffer.from(text, 'utf8');
		const packed = zlib.deflateRawSync(raw);
		const local = Buffer.alloc(30);
		local.writeUInt32LE(0x04034b50, 0);
		local.writeUInt16LE(8, 8);
		local.writeUInt32LE(packed.length, 18);
		local.writeUInt32LE(raw.length, 22);
		local.writeUInt16LE(nameBytes.length, 26);
		const central = Buffer.alloc(46);
		central.writeUInt32LE(0x02014b50, 0);
		central.writeUInt16LE(8, 10);
		central.writeUInt32LE(packed.length, 20);
		central.writeUInt32LE(raw.length, 24);
		central.writeUInt16LE(nameBytes.length, 28);
		central.writeUInt32LE(offset, 42);
		locals.push(local, nameBytes, packed);
		centrals.push(central, nameBytes);
		offset += local.length + nameBytes.length + packed.length;
	}
	const directory = Buffer.concat(centrals);
	const end = Buffer.alloc(22);
	end.writeUInt32LE(0x06054b50, 0);
	end.writeUInt16LE(entries.length, 8);
	end.writeUInt16LE(entries.length, 10);
	end.writeUInt32LE(directory.length, 12);
	end.writeUInt32LE(offset, 16);
	return Buffer.concat([...locals, directory, end]);
}

/**
 * Builds a PE32+ image whose .rsrc holds RCDATA resources, keyed by numeric
 * id or by name, the way Ahk2Exe stores the script and the bundle.
 */
function pe(resources, { signed = false } = {}) {
	const SECTION_RVA = 0x1000;
	const named = resources.filter(([key]) => typeof key === 'string');
	const numbered = resources.filter(([key]) => typeof key === 'number');
	const ordered = [...named, ...numbered];
	const parts = [];
	let size = 0;
	const reserve = (length) => {
		const at = size;
		const buffer = Buffer.alloc(length);
		parts.push(buffer);
		size += length;
		return { at, buffer };
	};
	const rootDir = reserve(16 + 8);
	const typeDir = reserve(16 + 8 * ordered.length);
	const langDirs = ordered.map(() => reserve(16 + 8));
	const dataEntries = ordered.map(() => reserve(16));
	const names = named.map(([key]) => {
		const text = Buffer.from(key, 'utf16le');
		const entry = reserve(2 + text.length);
		entry.buffer.writeUInt16LE(key.length, 0);
		text.copy(entry.buffer, 2);
		return entry;
	});
	const blobs = ordered.map(([, data]) => {
		const blob = reserve(data.length + ((8 - (data.length % 8)) % 8));
		data.copy(blob.buffer);
		return blob;
	});
	rootDir.buffer.writeUInt16LE(1, 14);
	rootDir.buffer.writeUInt32LE(10, 16);
	rootDir.buffer.writeUInt32LE((0x80000000 | typeDir.at) >>> 0, 20);
	typeDir.buffer.writeUInt16LE(named.length, 12);
	typeDir.buffer.writeUInt16LE(numbered.length, 14);
	ordered.forEach(([key, data], index) => {
		const id = typeof key === 'string' ? (0x80000000 | names[index].at) >>> 0 : key;
		typeDir.buffer.writeUInt32LE(id, 16 + index * 8);
		typeDir.buffer.writeUInt32LE((0x80000000 | langDirs[index].at) >>> 0, 20 + index * 8);
		langDirs[index].buffer.writeUInt16LE(1, 14);
		langDirs[index].buffer.writeUInt32LE(1033, 16);
		langDirs[index].buffer.writeUInt32LE(dataEntries[index].at, 20);
		dataEntries[index].buffer.writeUInt32LE(SECTION_RVA + blobs[index].at, 0);
		dataEntries[index].buffer.writeUInt32LE(data.length, 4);
	});
	const rsrc = Buffer.concat(parts);
	const headers = Buffer.alloc(0x400);
	headers.writeUInt16LE(0x5a4d, 0);
	headers.writeUInt32LE(0x40, 0x3c);
	headers.writeUInt32LE(0x00004550, 0x40);
	headers.writeUInt16LE(0x8664, 0x44);
	headers.writeUInt16LE(1, 0x46);
	headers.writeUInt16LE(240, 0x54);
	const optional = 0x58;
	headers.writeUInt16LE(0x20b, optional);
	const directories = optional + 112;
	headers.writeUInt32LE(SECTION_RVA, directories + 2 * 8);
	headers.writeUInt32LE(rsrc.length, directories + 2 * 8 + 4);
	if (signed) {
		headers.writeUInt32LE(0x400 + rsrc.length, directories + 4 * 8);
		headers.writeUInt32LE(8, directories + 4 * 8 + 4);
	}
	const section = optional + 240;
	headers.write('.rsrc', section, 'latin1');
	headers.writeUInt32LE(rsrc.length, section + 8);
	headers.writeUInt32LE(SECTION_RVA, section + 12);
	headers.writeUInt32LE(rsrc.length, section + 16);
	headers.writeUInt32LE(0x400, section + 20);
	return Buffer.concat([headers, rsrc, signed ? Buffer.alloc(8) : Buffer.alloc(0)]);
}

module.exports = { pe, zip };
