// tools/test/lib/editor-mutation-workspace-zip.cjs

/**
 * ==============================================================================
 * MODULE: Test ZIP Archives
 * DESCRIPTION:
 * Writes archives field by field from the PKWARE APPNOTE, so the reader is
 * checked against the format and not against the editor's own writer.
 * ==============================================================================
 */

'use strict';

const zlib = require('node:zlib');

const u16 = (value) => {
	const out = Buffer.alloc(2);
	out.writeUInt16LE(value);
	return out;
};
const u32 = (value) => {
	const out = Buffer.alloc(4);
	out.writeUInt32LE(value >>> 0);
	return out;
};

/** A local file header (APPNOTE 4.3.7). */
function localRecord(entry) {
	const name = entry.localName ?? entry.name;
	const extra = entry.localExtra || Buffer.alloc(0);
	return Buffer.concat([
		u32(entry.localSignature ?? 0x04034b50),
		Buffer.alloc(22),
		u16(name.length),
		u16(extra.length),
		name,
		extra
	]);
}

/** A central directory header (APPNOTE 4.3.12). */
function centralRecord(entry, offset) {
	const extra = entry.extra || Buffer.alloc(0);
	const comment = entry.comment || Buffer.alloc(0);
	return Buffer.concat([
		u32(entry.signature ?? 0x02014b50),
		u32(0),
		u16(entry.flags ?? 0),
		u16(entry.method),
		u32(0),
		u32(entry.crc),
		u32(entry.packed),
		u32(entry.size),
		u16(entry.name.length),
		u16(extra.length),
		u16(comment.length),
		Buffer.alloc(4),
		u32(entry.rights ?? 0),
		u32(entry.local ?? offset),
		entry.name,
		extra,
		comment
	]);
}

/** The end of central directory record (APPNOTE 4.3.16). */
function endRecord(count, offset, comment = Buffer.alloc(0)) {
	return Buffer.concat([
		u32(0x06054b50),
		u16(0),
		u16(0),
		u16(count),
		u16(count),
		u32(0),
		u32(offset),
		u16(comment.length),
		comment
	]);
}

/** One entry of a test archive: its content and the fields that describe it. */
function entry(name, text, over = {}) {
	const content = Buffer.from(text);
	const method = over.method ?? 0;
	const data = method === 0 ? content : zlib.deflateRawSync(content);
	return Object.assign(
		{
			name: Buffer.from(name),
			data,
			method,
			crc: zlib.crc32(content),
			packed: data.length,
			size: content.length
		},
		over
	);
}

function archive(entries, options = {}) {
	const parts = [];
	const central = [];
	let offset = 0;
	for (const item of entries) {
		const local = localRecord(item);
		central.push(centralRecord(item, offset));
		parts.push(local, item.data);
		offset += local.length + item.data.length;
	}
	const count = options.count ?? entries.length;
	return new Uint8Array(
		Buffer.concat([
			...parts,
			...central,
			endRecord(count, options.offset ?? offset, options.comment)
		])
	);
}

module.exports = { localRecord, centralRecord, endRecord, entry, archive };
