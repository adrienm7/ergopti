// tools/lib/zip-file.cjs

/**
 * ==============================================================================
 * MODULE: A Zip File Written Here
 * DESCRIPTION:
 * Packs named contents in one zip file (PKWARE APPNOTE, without its options). The
 * same contents always give the same bytes: no date, no attribute, the names in
 * order. A program that checks the SHA-256 of what it downloads relies on it.
 * ==============================================================================
 */

'use strict';

const zlib = require('node:zlib');

/** The version of the format that reads a deflated entry, and names in UTF-8. */
const NEEDED = 20;
const UTF8 = 0x0800;
const DEFLATED = 8;
/** The first day this format can write, 1980-01-01. */
const FIRST_DAY = (1 << 5) | 1;
const SIGNATURES = { entry: 0x04034b50, listed: 0x02014b50, end: 0x06054b50 };
/** How many bytes the fixed part of each record takes. */
const SIZES = { entry: 30, listed: 46, end: 22 };

/** Writes numbers one after the other: each is [value, bytes]. */
function record(size, numbers) {
	const out = Buffer.alloc(size);
	numbers.reduce((at, [value, bytes]) => out.writeUIntLE(value, at, bytes), 0);
	return out;
}

/**
 * @param {Record<string, Buffer | string>} contents By name, with « / » between folders.
 * @returns {Buffer} The zip file.
 */
function zipOf(contents) {
	const entries = [];
	const listed = [];
	let at = 0;
	for (const name of Object.keys(contents).sort()) {
		const bytes = Buffer.from(contents[name]);
		const packed = zlib.deflateRawSync(bytes, { level: zlib.constants.Z_BEST_COMPRESSION });
		const title = Buffer.from(name);
		const both = [
			[NEEDED, 2],
			[UTF8, 2],
			[DEFLATED, 2],
			[0, 2],
			[FIRST_DAY, 2],
			[zlib.crc32(bytes), 4],
			[packed.length, 4],
			[bytes.length, 4],
			[title.length, 2]
		];
		const entry = [record(SIZES.entry, [[SIGNATURES.entry, 4], ...both, [0, 2]]), title, packed];
		// Between the name's length and the entry's place: no extra field, comment, disk nor attribute.
		listed.push(
			record(SIZES.listed, [[SIGNATURES.listed, 4], [NEEDED, 2], ...both, [0, 6], [0, 6], [at, 4]]),
			title
		);
		entries.push(...entry);
		at += Buffer.concat(entry).length;
	}
	const list = Buffer.concat(listed);
	const count = Object.keys(contents).length;
	const end = record(SIZES.end, [
		[SIGNATURES.end, 4],
		[0, 4],
		[count, 2],
		[count, 2],
		[list.length, 4],
		[at, 4]
	]);
	return Buffer.concat([...entries, list, end]);
}

module.exports = { zipOf };
