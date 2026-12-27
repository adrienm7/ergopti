// tools/test/test-mutation-kbd-dll-image-parse.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Layout DLL Reader PE Parsing Tests
 * DESCRIPTION:
 * reader.cjs parsePe on images this test assembles byte by byte from the PE/COFF
 * specification: every header field it returns, the address lookups at their
 * exact bounds, relocation and export tables, and each refusal with its reason.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { kbdDll } = require('../lib/layouts/generator.cjs');

const { parsePe, DllError } = kbdDll('reader.cjs');

const PE = 0x40;
const OPT = PE + 24;
const DATA_RAW = 0x200;
const DATA_RVA = 0x1000;

/**
 * A minimal image: headers, one section of `rawSize` bytes at file offset 0x200
 * and RVA 0x1000, and whatever `fill` writes into it.
 */
function image({ plus = false, rawSize = 0x100, vsize = 0x80, length, count = 1, dirs = {} } = {}) {
	const b = Buffer.alloc(length === undefined ? DATA_RAW + rawSize : length);
	const full = Buffer.alloc(Math.max(b.length, 0x400));
	full.writeUInt16LE(0x5a4d, 0);
	full.writeUInt32LE(PE, 0x3c);
	full.writeUInt32LE(0x4550, PE);
	full.writeUInt16LE(plus ? 0x8664 : 0x014c, PE + 4);
	full.writeUInt16LE(count, PE + 6);
	const optSize = plus ? 0xf0 : 0xe0;
	full.writeUInt16LE(optSize, PE + 20);
	full.writeUInt16LE(0x2000, PE + 22);
	full.writeUInt16LE(plus ? 0x20b : 0x10b, OPT);
	full.writeUInt32LE(0x1234, OPT + 16);
	if (plus) full.writeBigUInt64LE(0x180000000n, OPT + 24);
	else {
		full.writeUInt32LE(0x999, OPT + 24);
		full.writeUInt32LE(0x10000000, OPT + 28);
	}
	full.writeUInt16LE(1, OPT + 68);
	const dirAt = OPT + (plus ? 112 : 96);
	for (const [index, [rva, size]] of Object.entries(dirs)) {
		full.writeUInt32LE(rva, dirAt + 8 * index);
		full.writeUInt32LE(size, dirAt + 8 * index + 4);
	}
	const table = OPT + optSize;
	full.write('.data\0\0\0', table, 'latin1');
	full.writeUInt32LE(vsize, table + 8);
	full.writeUInt32LE(DATA_RVA, table + 12);
	full.writeUInt32LE(rawSize, table + 16);
	full.writeUInt32LE(DATA_RAW, table + 20);
	full.writeUInt32LE(0x40000040, table + 36);
	full.copy(b);
	return b;
}

const refused = (bytes, reason, where) =>
	assert.throws(
		() => parsePe(bytes),
		(error) => {
			assert.ok(error instanceof DllError);
			assert.equal(error.name, 'DllError');
			assert.equal(error.code, 'kbd_dll_invalid');
			assert.equal(error.reason, reason);
			assert.equal(error.message, `kbd dll: ${reason}${where ? ` (${where})` : ''}`);
			return true;
		}
	);
const edit = (change, options) => {
	const bytes = image(options);
	change(bytes);
	return bytes;
};

// The header fields, for both optional-header widths.
for (const plus of [false, true]) {
	const img = parsePe(image({ plus, dirs: { 3: [7, 9], 15: [11, 13] } }));
	assert.equal(img.machine, plus ? 'x64' : 'x86');
	assert.equal(img.plus, plus);
	assert.equal(img.imageBase, plus ? 0x180000000 : 0x10000000);
	assert.equal(img.entry, 0x1234);
	assert.equal(img.subsystem, 1);
	assert.equal(img.dirs.length, 16);
	assert.deepEqual(img.dirs[3], { rva: 7, size: 9 });
	assert.deepEqual(img.dirs[15], { rva: 11, size: 13 });
	assert.deepEqual(img.sections, [
		{ name: '.data', vsize: 0x80, rva: 0x1000, rawSize: 0x100, raw: 0x200, flags: 0x40000040 }
	]);
	assert.deepEqual(img.exports, []);
	assert.equal(img.relocs.size, 0);
}
const arm = parsePe(edit((b) => b.writeUInt16LE(0xaa64, PE + 4), { plus: true }));
assert.equal(arm.machine, 'arm64');
const named = parsePe(edit((b) => b.write('a\0b\0cd\0\0', OPT + 0xe0, 'latin1')));
assert.equal(named.sections[0].name, 'a\0b\0cd', 'only the trailing zeros are padding');

// Refusals, in the order the parser meets them.
refused(Buffer.from([0x4d, 0x5a]), 'no MZ header');
refused(
	edit((b) => b.writeUInt16LE(0x5a4e, 0)),
	'no MZ header'
);
refused(image({ length: 63 }), 'no MZ header');
refused(image({ length: 64 }), 'no PE signature');
const tiny = (at) => {
	const b = Buffer.alloc(64);
	b.writeUInt16LE(0x5a4d, 0);
	b.writeUInt32LE(at, 0x3c);
	if (at + 4 <= 64) b.writeUInt32LE(0x4550, at);
	return b;
};
refused(tiny(40), 'unknown machine');
refused(tiny(41), 'no PE signature');
refused(
	edit((b) => b.writeUInt32LE(0x4551, PE)),
	'no PE signature'
);
refused(
	edit((b) => b.writeUInt16LE(0x200, PE + 4)),
	'unknown machine'
);
refused(
	edit((b) => b.writeUInt16LE(0x0102, PE + 22)),
	'not a DLL'
);

// The headers must hold both the sixteen directories and the section table.
const tableEnd = OPT + 0xe0 + 40;
assert.equal(parsePe(image({ length: tableEnd })).sections.length, 1);
refused(image({ length: tableEnd - 1 }), 'truncated headers');
const directoriesEnd = OPT + 96 + 128;
const noSections = (length) => edit((b) => b.writeUInt16LE(0x10, PE + 20), { count: 0, length });
assert.equal(parsePe(noSections(directoriesEnd)).sections.length, 0);
refused(noSections(directoriesEnd - 1), 'truncated headers');
const directoriesEnd64 = OPT + 112 + 128;
const noSections64 = (length) =>
	edit((b) => b.writeUInt16LE(0x10, PE + 20), { plus: true, count: 0, length });
assert.equal(parsePe(noSections64(directoriesEnd64)).sections.length, 0);
refused(noSections64(directoriesEnd64 - 1), 'truncated headers');

refused(
	edit((b) => b.writeUInt16LE(0x30b, OPT)),
	'unknown optional header'
);
refused(
	edit((b) => b.writeUInt16LE(0x8664, PE + 4)),
	'machine and optional header disagree'
);
refused(
	edit((b) => b.writeUInt16LE(0x014c, PE + 4), { plus: true }),
	'machine and optional header disagree'
);

// Address lookups: the section is as long as the larger of its two sizes, the
// bytes read must be initialized and inside the file.
const small = parsePe(image({ rawSize: 0x40, vsize: 0x80 }));
assert.equal(small.section(0x1000).name, '.data');
assert.equal(small.section(0x107f).name, '.data');
assert.equal(small.section(0x1080), undefined);
assert.equal(small.section(0xfff), undefined);
assert.equal(parsePe(image({ rawSize: 0x80, vsize: 0x40 })).section(0x107f).name, '.data');
assert.equal(small.offset(0x1000), 0x200);
assert.equal(small.offset(0x103f), 0x23f);
assert.equal(small.offset(0x103c, 4), 0x23c);
const reason = (lookup, text) =>
	assert.throws(lookup, (error) => error.message === `kbd dll: ${text}`, text);
reason(() => small.offset(0x1080), 'address outside every section (rva 0x1080)');
reason(() => small.offset(0x1040), 'read past initialized data (rva 0x1040)');
reason(() => small.offset(0x103d, 4), 'read past initialized data (rva 0x103d)');
const cut = parsePe(image({ rawSize: 0x40, length: 0x220 + 0x100 - 0x100 }));
reason(() => cut.offset(0x1020), 'truncated section data (rva 0x1020)');
assert.equal(cut.offset(0x101f), 0x21f);
reason(() => cut.offset(0x101d, 4), 'truncated section data (rva 0x101d)');
assert.equal(cut.offset(0x101c, 4), 0x21c);

// Base relocations: blocks of one page each, type 0 entries are padding.
const relocBytes = (blocks) =>
	Buffer.concat(
		blocks.map(([page, size, entries]) => {
			const block = Buffer.alloc(8 + 2 * entries.length);
			block.writeUInt32LE(page, 0);
			block.writeUInt32LE(size === null ? block.length : size, 4);
			entries.forEach((e, i) => block.writeUInt16LE(e, 8 + 2 * i));
			return block;
		})
	);
const withRelocs = (blocks, size) => {
	const data = relocBytes(blocks);
	const bytes = image({ dirs: { 5: [DATA_RVA, size === undefined ? data.length : size] } });
	data.copy(bytes, DATA_RAW);
	return bytes;
};
const relocs = parsePe(
	withRelocs([
		[0x2000, null, [0x3004, 0xaffc, 0x0008, 0x0000]],
		[0x5000, null, [0x3010, 0x1012]]
	])
).relocs;
assert.deepEqual(
	[...relocs],
	[
		[0x2004, 3],
		[0x2ffc, 10],
		[0x5010, 3],
		[0x5012, 1]
	]
);
assert.equal(parsePe(withRelocs([[0x2000, 8, []]])).relocs.size, 0, 'an empty block');
refused(withRelocs([[0x2000, 6, []]], 8), 'bad relocation block');
refused(withRelocs([[0x2000, 0, []]], 8), 'bad relocation block');
refused(withRelocs([[0x2000, 11, [0x3004, 0]]], 12), 'bad relocation block');

/** Exports: a 40-byte directory at 0x1000, then its three arrays and names. */
function withExports({ base = 1, nFunc = 2, names = ['One', 'Two'], index = [1, 0], tail } = {}) {
	const bytes = image({ rawSize: 0x100, dirs: { 0: [DATA_RVA, 40] } });
	const at = (rva) => DATA_RAW + rva - DATA_RVA;
	const e = at(DATA_RVA);
	[base, nFunc, names.length, 0x1040, 0x1050, 0x1060].forEach((v, i) =>
		bytes.writeUInt32LE(v, e + 16 + 4 * i)
	);
	bytes.writeUInt32LE(0xaaaa, at(0x1040));
	bytes.writeUInt32LE(0xbbbb, at(0x1044));
	let nameRva = 0x1070;
	names.forEach((name, i) => {
		bytes.writeUInt32LE(nameRva, at(0x1050 + 4 * i));
		bytes.write(`${name}\0`, at(nameRva), 'latin1');
		bytes.writeUInt16LE(index[i], at(0x1060 + 2 * i));
		nameRva += name.length + 1;
	});
	if (tail) tail(bytes, at);
	return bytes;
}
assert.deepEqual(parsePe(withExports({ base: 5 })).exports, [
	{ name: 'One', ordinal: 6, rva: 0xbbbb },
	{ name: 'Two', ordinal: 5, rva: 0xaaaa }
]);
refused(withExports({ index: [2, 0] }), 'export index out of range');
/** The second name runs from `from` to the end of the section without a zero. */
const endless =
	(from, after = 0) =>
	(bytes, at) => {
		bytes.writeUInt32LE(from, at(0x1054));
		bytes.fill(0x41, at(from), bytes.length - after);
	};
refused(withExports({ tail: endless(0x10f0) }), 'unterminated export name', 'rva 0x10f0');
const beyond = Buffer.concat([withExports({ tail: endless(0x10f0) }), Buffer.alloc(4)]);
refused(beyond, 'unterminated export name', 'rva 0x10f0');
assert.equal(
	parsePe(
		withExports({
			tail: (bytes, at) => {
				endless(0x10f0)(bytes, at);
				bytes[bytes.length - 1] = 0;
			}
		})
	).exports[1].name,
	'A'.repeat(15),
	'a name ending on the last byte of the section'
);

// Every read may end on the last initialized byte of its section.
const lastBlock = relocBytes([[0x2000, null, [0x3004, 0]]]);
const atEnd = image({ dirs: { 5: [0x1100 - lastBlock.length, lastBlock.length] } });
lastBlock.copy(atEnd, atEnd.length - lastBlock.length);
assert.deepEqual([...parsePe(atEnd).relocs], [[0x2004, 3]]);
const emptyBlock = image({ dirs: { 5: [0x10f8, 8] } });
emptyBlock.writeUInt32LE(8, emptyBlock.length - 4);
assert.equal(parsePe(emptyBlock).relocs.size, 0);
assert.deepEqual(parsePe(withExports({ index: [0, 1] })).exports, [
	{ name: 'One', ordinal: 1, rva: 0xaaaa },
	{ name: 'Two', ordinal: 2, rva: 0xbbbb }
]);
const lastDirectory = withExports({ names: [] });
lastDirectory.writeUInt32LE(0x1100 - 40, OPT + 96);
assert.deepEqual(parsePe(lastDirectory).exports, []);
/** One export whose given array (its pointer at that directory field) ends the section. */
const arrayAtEnd = (field, size, value) =>
	withExports({
		names: ['One'],
		index: [0],
		tail: (bytes, at) => {
			bytes.writeUInt32LE(0x1100 - size, at(DATA_RVA) + field);
			bytes.writeUIntLE(value, at(0x1100 - size), size);
		}
	});
assert.equal(parsePe(arrayAtEnd(28, 4, 0xcccc)).exports[0].rva, 0xcccc);
assert.equal(parsePe(arrayAtEnd(32, 4, 0x1070)).exports[0].name, 'One');
assert.equal(parsePe(arrayAtEnd(36, 2, 0)).exports[0].rva, 0xaaaa);

console.log('[OK] kbd dll reader: PE headers, address bounds, relocations, exports, refusals');
