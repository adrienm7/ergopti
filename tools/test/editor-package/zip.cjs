// tools/test/editor-package/zip.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor ZIP Writer Behaviour Tests
 * DESCRIPTION:
 * Reads the archives LayoutZipWriter.pack builds with a reader written from the
 * PKWARE APPNOTE record layouts, and checks every field, the CRC against zlib,
 * both text encodings, path refusals and the ZIP32 limits.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const zlib = require('node:zlib');
const { loadEditorPackage } = require('../lib/layout-editor-package.cjs');

const { Zip } = loadEditorPackage();
const u16 = (b, at) => b.readUInt16LE(at);
const u32 = (b, at) => b.readUInt32LE(at);
// 1980-01-01 as an MS-DOS date: year offset 0, month 1, day 1.
const DOS_DATE_1980 = (1 << 5) | 1;

// ============================
// ======= 1/ Reader ==========
// ============================

/** Reads a stored archive back, asserting the APPNOTE invariants of every record. */
function unzip(bytes) {
	const b = Buffer.from(bytes);
	const end = b.length - 22;
	assert.equal(u32(b, end), 0x06054b50, 'end of central directory signature');
	assert.equal(u16(b, end + 4), 0, 'disk number');
	assert.equal(u16(b, end + 6), 0, 'central directory disk');
	assert.equal(u16(b, end + 20), 0, 'comment length');
	const count = u16(b, end + 8);
	assert.equal(u16(b, end + 10), count, 'total entries');
	const size = u32(b, end + 12);
	const start = u32(b, end + 16);
	assert.equal(start + size, end, 'the central directory ends at the end record');
	let at = start;
	let expected = 0;
	const entries = [];
	for (let i = 0; i < count; i++) {
		assert.equal(u32(b, at), 0x02014b50, 'central signature');
		assert.equal(u16(b, at + 4), 20, 'version made by 2.0');
		assert.equal(u16(b, at + 6), 20, 'version needed 2.0');
		assert.equal(u16(b, at + 8), 0x0800, 'UTF-8 name flag');
		assert.equal(u16(b, at + 10), 0, 'stored');
		assert.equal(u16(b, at + 12), 0, 'time');
		assert.equal(u16(b, at + 14), DOS_DATE_1980, 'date');
		const crc = u32(b, at + 16);
		const compressed = u32(b, at + 20);
		assert.equal(u32(b, at + 24), compressed, 'stored sizes are equal');
		const nameLength = u16(b, at + 28);
		for (const field of [30, 32, 34, 36]) assert.equal(u16(b, at + field), 0);
		assert.equal(u32(b, at + 38), 0, 'external attributes');
		const local = u32(b, at + 42);
		assert.equal(local, expected, 'local entries are contiguous');
		const name = b.subarray(at + 46, at + 46 + nameLength);
		assert.equal(u32(b, local), 0x04034b50, 'local signature');
		assert.equal(u16(b, local + 4), 20);
		assert.equal(u16(b, local + 6), 0x0800);
		assert.equal(u16(b, local + 8), 0);
		assert.equal(u16(b, local + 10), 0);
		assert.equal(u16(b, local + 12), DOS_DATE_1980);
		assert.equal(u32(b, local + 14), crc);
		assert.equal(u32(b, local + 18), compressed);
		assert.equal(u32(b, local + 22), compressed);
		assert.equal(u16(b, local + 26), nameLength);
		assert.equal(u16(b, local + 28), 0, 'no local extra field');
		assert(b.subarray(local + 30, local + 30 + nameLength).equals(name), 'same name twice');
		const data = b.subarray(local + 30 + nameLength, local + 30 + nameLength + compressed);
		assert.equal(crc, zlib.crc32(data), 'CRC-32 of the stored bytes');
		entries.push({ path: name.toString('utf8'), data: Buffer.from(data) });
		expected = local + 30 + nameLength + compressed;
		at += 46 + nameLength;
	}
	assert.equal(expected, start, 'the central directory follows the last entry');
	assert.equal(at, end);
	return entries;
}

// ===================================
// ======= 2/ CRC and encodings ======
// ===================================

// The IEEE 802.3 check value, and zlib on every byte value.
assert.equal(Zip.crc32(Buffer.from('123456789')), 0xcbf43926);
assert.equal(Zip.crc32(new Uint8Array(0)), 0);
const every = Uint8Array.from({ length: 1024 }, (_, i) => (i * 7 + (i >> 8)) & 0xff);
assert.equal(Zip.crc32(every), zlib.crc32(every));
assert.equal(Zip.crc32(every), zlib.crc32(every), 'a second call reuses the table correctly');

assert.deepEqual(Buffer.from(Zip.encode('é€', 'utf8')), Buffer.from('é€', 'utf8'));
assert.deepEqual(Buffer.from(Zip.encode('aé€😀', 'utf16le')), Buffer.from('aé€😀', 'utf16le'));
assert.equal(Zip.encode('', 'utf16le').length, 0);
assert.throws(() => Zip.encode('a', 'latin1'), { message: 'zip: unknown encoding latin1' });
assert.throws(() => Zip.pack([{ path: 'a', text: 'a' }]), {
	message: 'zip: unknown encoding undefined'
});

// ==============================
// ======= 3/ Archives ==========
// ==============================

const archive = Zip.pack([
	{ path: 'dir/é.txt', text: 'héllo\n', encoding: 'utf8' },
	{ path: 'dir/a..b/..c.strings', text: '"a" = "😀";', encoding: 'utf16le' },
	{ path: 'bin.dll', bytes: Uint8Array.of(0, 255, 1), text: 'ignored', encoding: 'utf8' },
	{ path: 'arr', bytes: [1, 2], text: 'x', encoding: 'utf8' }
]);
assert(archive instanceof Uint8Array);
assert.deepEqual(
	unzip(archive).map((entry) => [entry.path, entry.data.toString('hex')]),
	[
		['dir/é.txt', Buffer.from('héllo\n').toString('hex')],
		['dir/a..b/..c.strings', Buffer.from('"a" = "😀";', 'utf16le').toString('hex')],
		['bin.dll', '00ff01'],
		['arr', Buffer.from('x').toString('hex')]
	]
);
assert.deepEqual(unzip(Zip.pack([])), [], 'an empty archive is only the end record');
assert.equal(Zip.pack([]).length, 22);
assert.deepEqual(Zip.pack([{ path: 'a/', text: '', encoding: 'utf8' }]).length, 30 + 46 + 4 + 22);

// ===============================
// ======= 4/ Refusals ===========
// ===============================

for (const path of ['/etc/passwd', '..', '../a', 'a/../b', 'a/..'])
	assert.throws(() => Zip.pack([{ path, text: '', encoding: 'utf8' }]), {
		message: `zip: unsafe path ${path}`
	});
for (const path of ['', undefined])
	assert.throws(() => Zip.pack([{ path, text: '', encoding: 'utf8' }]), {
		message: `zip: unsafe path ${path}`
	});

// ================================
// ======= 5/ ZIP32 limits ========
// ================================

const empty = new Uint8Array(0);
const many = (count) => Array.from({ length: count }, () => ({ path: 'a', bytes: empty }));
// 0xFFFF and 0xFFFFFFFF are the ZIP64 markers (APPNOTE 4.4.1.4): no plain field holds them.
assert.throws(() => Zip.pack(many(0xffff)), { message: 'zip: too many entries' });
assert.equal(u16(Buffer.from(Zip.pack(many(0xfffe))).subarray(-22), 10), 0xfffe);

// Sizes past 4 GiB cannot be allocated in a test: a view that declares a length
// stands for them, and throws once the writer starts reading it.
const reading = new Error('reading');
function declared(length) {
	const bytes = new Uint8Array(0);
	Object.defineProperty(bytes, 'length', { value: length });
	Object.defineProperty(bytes, Symbol.iterator, {
		value: () => {
			throw reading;
		}
	});
	return bytes;
}
const tooLarge = { message: 'zip: archive too large' };
assert.throws(() => Zip.pack([{ path: 'a', bytes: declared(0xffffffff) }]), tooLarge);
assert.throws(
	() => Zip.pack([{ path: 'a', bytes: declared(0xfffffffe) }]),
	(error) => error === reading
);
// The offset of an entry is limited too: the first entry ends at `offset`.
const after = (offset) => {
	const first = new Uint8Array(0);
	Object.defineProperty(first, 'length', { value: offset - 31 });
	return [
		{ path: 'a', bytes: first },
		{ path: 'b', bytes: declared(0) }
	];
};
assert.throws(
	() => Zip.pack(after(0xfffffffe)),
	(error) => error === reading
);
assert.throws(() => Zip.pack(after(0xffffffff)), tooLarge);
// The last entry's end is where the directory starts: it has the same limit.
const unread = new Uint8Array(0);
Object.defineProperty(unread, 'length', { value: 0xfffffffe });
Object.defineProperty(unread, Symbol.iterator, { value: () => [][Symbol.iterator]() });
assert.throws(() => Zip.pack([{ path: 'a', bytes: unread }]), tooLarge);

console.log('[OK] editor mutation: ZIP writer');
