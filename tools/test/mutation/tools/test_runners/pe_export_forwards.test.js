// tools/test/mutation/tools/test_runners/pe_export_forwards.test.js

/**
 * ==============================================================================
 * MODULE: Forwards Added To A DLL
 * DESCRIPTION:
 * Every byte of a completed DLL: the new section, the headers that name it, the
 * tables sorted as the Windows loader searches them, and the images refused.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import test from 'node:test';

const require = createRequire(import.meta.url);
const { addExportForwards, readExports } = require('../../../lib/pe-export-forwards.cjs');

const PE = 0x80;
const OPTIONAL = PE + 24;
const TABLE = OPTIONAL + 0xf0;
const RAW = 0x200;
const FIRST = 0x1000;
const SECOND = 0x3000;
const SECOND_RAW = 0x400;

/** Writes 32-bit values at offsets from a base. */
function put(image, base, values) {
	for (const [offset, value] of Object.entries(values))
		image.writeUInt32LE(value, base + Number(offset));
}

/**
 * A 64-bit DLL of two sections whose exports stand in the second one: `Zeta` and
 * `Alpha` are code, `Moved` a forward. The names' order is not the functions'.
 */
function dll({ virtual = 0x180, size = 0x600 } = {}) {
	const image = Buffer.alloc(size);
	put(image, 0, { 0x3c: PE });
	image.write('PE\0\0', PE, 'latin1');
	image.writeUInt16LE(2, PE + 6);
	image.writeUInt16LE(0xf0, PE + 20);
	image.writeUInt16LE(0x20b, OPTIONAL);
	put(image, OPTIONAL, { 32: 0x1000, 36: 0x200, 56: 0x4000, 60: RAW, 112: SECOND, 116: 0x100 });
	put(image, TABLE, { 8: 0x1800, 12: FIRST, 16: 0x200, 20: RAW });
	put(image, TABLE + 40, { 8: virtual, 12: SECOND, 16: 0x200, 20: SECOND_RAW });
	// The directory: its name, the first ordinal, the counts and the three tables.
	put(image, SECOND_RAW, { 0: 7, 12: SECOND + 0x60, 16: 5, 20: 3, 24: 3 });
	put(image, SECOND_RAW, { 28: SECOND + 0x28, 32: SECOND + 0x34, 36: SECOND + 0x40 });
	put(image, SECOND_RAW + 0x28, { 0: SECOND + 0x80, 4: 0x1010, 8: 0x1020 });
	put(image, SECOND_RAW + 0x34, { 0: SECOND + 0x70, 4: SECOND + 0x76, 8: SECOND + 0x7b });
	[2, 0, 1].forEach((index, at) => image.writeUInt16LE(index, SECOND_RAW + 0x40 + at * 2));
	for (const [at, text] of Object.entries({
		0x60: 'two.dll',
		0x70: 'Alpha',
		0x76: 'Move',
		0x7b: 'Zeta',
		0x80: 'other.Move'
	}))
		image.write(text, SECOND_RAW + Number(at), 'latin1');
	return image;
}
const entries = (image) => Object.fromEntries(readExports(image));
const KNOWN = { Alpha: 0x1020, Move: 'other.Move', Zeta: 0x1010 };

test('the exports are read whatever section and order they have', () => {
	assert.deepEqual(entries(dll()), KNOWN);
});

test('an address at the end of the directory is code, not a forward', () => {
	const image = dll();
	put(image, SECOND_RAW + 0x28, { 4: SECOND + 0x100 });
	assert.equal(entries(image).Zeta, SECOND + 0x100);
});

test('a forward may stand at the first byte of the directory', () => {
	const image = dll();
	put(image, SECOND_RAW + 0x28, { 4: SECOND });
	assert.equal(entries(image).Zeta, '\x07');
});

test('a name keeps its bytes, whatever they are', () => {
	assert.equal(entries(addExportForwards(dll(), { 'B\xe9': 'k.\xe9' }))['B\xe9'], 'k.\xe9');
});

test('an image without anything to add is returned as it is', () => {
	const image = dll();
	assert.equal(addExportForwards(image, { Alpha: 'x.Y' }), image);
	assert.equal(addExportForwards(image, {}), image);
});

test('each header names the new section, and the old bytes stay', () => {
	const source = dll();
	const image = addExportForwards(source, { Beta: 'k.Real', Nu: 'k.Nu' });
	assert.deepEqual(entries(image), { ...KNOWN, Beta: 'k.Real', Nu: 'k.Nu' });
	assert.equal(image.length, 0x800, 'whole pieces of the file alignment');
	assert.deepEqual(image.subarray(RAW, 0x600), source.subarray(RAW));
	assert.equal(image.readUInt16LE(PE + 6), 3);
	const header = image.subarray(TABLE + 80, TABLE + 120);
	assert.equal(header.toString('latin1', 0, 8), '.fwd\0\0\0\0');
	const length = header.readUInt32LE(8);
	assert.deepEqual(
		[12, 16, 20, 24, 28, 32, 36].map((at) => header.readUInt32LE(at)),
		[0x4000, 0x200, 0x600, 0, 0, 0, 0x40000040]
	);
	assert.equal(image.readUInt32LE(OPTIONAL + 56), 0x5000, 'the image is one page longer');
	assert.deepEqual(
		[image.readUInt32LE(OPTIONAL + 112), image.readUInt32LE(OPTIONAL + 116)],
		[0x4000, length]
	);
	const content = image.subarray(0x600, 0x600 + length);
	const text = (at) => content.toString('latin1', at, content.indexOf(0, at));
	const word = (at) => content.readUInt32LE(at);
	assert.deepEqual([word(0), word(16)], [7, 5], 'the other fields of the directory are kept');
	assert.equal(text(word(12) - 0x4000), 'two.dll');
	assert.deepEqual([20, 24, 28, 32, 36].map(word), [5, 5, 0x4000 + 40, 0x4000 + 60, 0x4000 + 80]);
	const names = [0, 1, 2, 3, 4].map((at) => text(word(60 + at * 4) - 0x4000));
	assert.deepEqual(names, ['Alpha', 'Beta', 'Move', 'Nu', 'Zeta'], 'searched by halves');
	assert.deepEqual(
		[0, 1, 2, 3, 4].map((at) => content.readUInt16LE(80 + at * 2)),
		[2, 3, 0, 4, 1]
	);
	assert.equal(length, 90 + 8 + 11 + 7 + 5 + 6 + 5 + 5 + 3 + 5, 'the tables, then each text once');
	assert.ok(image.subarray(0x600 + length).every((byte) => byte === 0));
});

test('the new section follows the larger of the two sizes of the last one', () => {
	const at = (options) =>
		addExportForwards(dll(options), { B: 'k.R' }).readUInt32LE(OPTIONAL + 112);
	assert.equal(at({ virtual: 0x1001 }), 0x5000);
	assert.equal(at({ virtual: 0x1000 }), 0x4000);
	assert.equal(at({ virtual: 0 }), 0x4000, 'its size in the file counts too');
});

test('an unaligned file is completed at the next piece', () => {
	const image = addExportForwards(dll({ size: 0x601 }), { B: 'k.R' });
	assert.equal(image.readUInt32LE(TABLE + 80 + 20), 0x800);
	assert.equal(entries(image).B, 'k.R');
});

test('an image this cannot complete is refused', () => {
	const with_ = (change) => {
		const image = dll();
		change(image);
		return () => addExportForwards(image, { B: 'k.R' });
	};
	assert.throws(
		with_((image) => image.write('NE', PE)),
		/only a 64-bit PE image/
	);
	assert.throws(
		with_((image) => image.writeUInt16LE(0x10b, OPTIONAL)),
		/only a 64-bit PE image/
	);
	assert.throws(
		with_((image) => put(image, OPTIONAL, { 112: 0 })),
		/exports nothing/
	);
	assert.throws(
		with_((image) => put(image, OPTIONAL, { 112: 0x2800 })),
		/no section holds address 10240/
	);
	const room = TABLE + 120;
	assert.throws(
		with_((image) => put(image, OPTIONAL, { 60: room - 1 })),
		/no room for another/
	);
	assert.doesNotThrow(with_((image) => put(image, OPTIONAL, { 60: room })));
});
