// packages/layout/generator/tests/common/unit/pe-writer.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard DLL PE Writer Tests
 * DESCRIPTION:
 * Reads the four images of the compiler-free DLL writer with a reader written
 * from the PE/COFF specification (lib/pe-writer-fixtures.cjs) and compares every
 * field with the specification or a value worked by hand:
 * 1. the headers, the sections, the padding and the checksum;
 * 2. the export and the machine code that returns the tables;
 * 3. the base relocation of each table pointer;
 * 4. the refusals and the determinism.
 * The tables are in pe-writer-tables.test.cjs, the resources in
 * pe-writer-resources.test.cjs.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const Writer = require('../../../src/common/kbd-dll/pe-writer.cjs');
const { assertZero, roundUp } = require('./lib/pe-writer-bytes.cjs');
const {
	ARCHES,
	largeModel,
	minimalModel,
	onEach,
	read,
	readImage,
	richModel
} = require('./lib/pe-writer-fixtures.cjs');
const { fileChecksum } = require('./lib/pe-writer-parts.cjs');

// ==========================================
// ======= 1/ Headers and sections ==========
// ==========================================

// Machine types, characteristics and magic numbers of the PE specification:
// EXECUTABLE_IMAGE 0x2, LARGE_ADDRESS_AWARE 0x20, 32BIT_MACHINE 0x100, DLL 0x2000;
// HIGH_ENTROPY_VA 0x20, DYNAMIC_BASE 0x40, NX_COMPAT 0x100, NO_SEH 0x400.
const HEADERS = {
	x86: { machine: 0x14c, chars: 0x2102, magic: 0x10b, size: 224, base: 0x10000000, dll: 0x540 },
	wow64: { machine: 0x14c, chars: 0x2102, magic: 0x10b, size: 224, base: 0x10000000, dll: 0x540 },
	x64: { machine: 0x8664, chars: 0x2022, magic: 0x20b, size: 240, base: 0x180000000, dll: 0x160 },
	arm64: { machine: 0xaa64, chars: 0x2022, magic: 0x20b, size: 240, base: 0x180000000, dll: 0x160 }
};

onEach('every header field', (image, arch) => {
	const expected = HEADERS[arch];
	const [text, rdata, rsrc, reloc] = image.sections;
	assert.equal(image.dos.magic, '\u5a4d', 'MZ');
	assert.equal(image.dos.peOffset, 0x40);
	assert.equal(image.signature, 0x4550, 'PE and two zero bytes');
	assert.deepEqual(image.coff, {
		machine: expected.machine,
		sections: 4,
		timestamp: 0,
		symbolTable: 0,
		symbols: 0,
		optionalSize: expected.size,
		characteristics: expected.chars
	});
	assert.deepEqual(image.optional, {
		magic: expected.magic,
		linkerMajor: 14,
		linkerMinor: 0,
		sizeOfCode: 0x200,
		sizeOfInitializedData: rdata.rawSize + rsrc.rawSize + reloc.rawSize,
		sizeOfUninitializedData: 0,
		entryPoint: 0,
		baseOfCode: text.rva,
		baseOfData: expected.magic === 0x10b ? rdata.rva : null,
		imageBase: expected.base,
		sectionAlignment: 0x1000,
		fileAlignment: 0x200,
		osVersion: [6, 0],
		imageVersion: [0, 0],
		subsystemVersion: [6, 0],
		win32Version: 0,
		sizeOfImage: roundUp(reloc.rva + reloc.virtualSize, 0x1000),
		sizeOfHeaders: 0x400,
		checksum: image.optional.checksum,
		subsystem: 1,
		dllCharacteristics: expected.dll,
		stackReserve: 0x100000,
		stackCommit: 0x1000,
		heapReserve: 0x100000,
		heapCommit: 0x1000,
		loaderFlags: 0,
		directoryCount: 16
	});
});

onEach('only the export, resource and relocation directories', (image) => {
	const [, , rsrc, reloc] = image.sections;
	image.directories.forEach(([rva, size], i) => {
		if (i === 2) assert.deepEqual([rva, size], [rsrc.rva, rsrc.virtualSize]);
		else if (i === 5) assert.deepEqual([rva, size], [reloc.rva, reloc.virtualSize]);
		// 40 bytes of directory, one address, one name, one ordinal, then the two names.
		else if (i === 0) assert.equal(size, 50 + image.exports.dllName.length + 1 + 19);
		else assert.deepEqual([rva, size], [0, 0], `directory ${i}`);
	});
});

onEach('sections aligned to pages in memory and sectors in the file', (image, arch) => {
	assert.deepEqual(
		image.sections.map((s) => [s.name, s.characteristics]),
		[
			// CNT_CODE, MEM_EXECUTE, MEM_READ; CNT_INITIALIZED_DATA, MEM_READ; and MEM_DISCARDABLE.
			['.text', 0x60000020],
			['.rdata', 0x40000040],
			['.rsrc', 0x40000040],
			['.reloc', 0x42000040]
		]
	);
	assert.equal(image.sections[0].virtualSize, { x86: 6, wow64: 7, x64: 8, arm64: 12 }[arch]);
	let rva = 0x1000;
	let raw = 0x400;
	for (const s of image.sections) {
		assert.deepEqual([s.rva, s.raw], [rva, raw], `${s.name} follows the section before it`);
		assert.equal(s.rawSize, roundUp(s.virtualSize, 0x200));
		assert.deepEqual([s.relocationsAt, s.linesAt, s.relocationCount, s.lineCount], [0, 0, 0, 0]);
		assertZero(
			image.r.slice(s.raw + s.virtualSize, s.rawSize - s.virtualSize),
			`the end of ${s.name}`
		);
		rva = roundUp(rva + s.virtualSize, 0x1000);
		raw += s.rawSize;
	}
	assert.equal(image.r.length, raw, 'the file ends with its last section');
	assertZero(image.r.slice(2, 0x3a), 'the DOS header but its magic and offset');
	assertZero(image.r.slice(image.headersEnd, 0x400 - image.headersEnd), 'the end of the headers');
});

onEach('the checksum is that of the whole file', (image) => {
	const bytes = image.r.slice(0, image.r.length);
	assert.equal(image.optional.checksum, fileChecksum(bytes, image.checksumAt));
});

// ===================================
// ======= 2/ The checksum ===========
// ===================================

test('the checksum adds little-endian words, folds each carry and adds the length', () => {
	const none = 100;
	const cases = [
		{ bytes: [], at: none, sum: 0 },
		{ bytes: [0x01, 0x02], at: none, sum: 0x0201 + 2 },
		// An odd length: the last byte is a word of its own, its high byte zero.
		{ bytes: [0x03], at: none, sum: 3 + 1 },
		{ bytes: [0x01, 0x02, 0x03], at: none, sum: 0x0204 + 3 },
		// 0xffff is not a carry; 0xffff + 2 = 0x10001, whose carry comes back: 2.
		{ bytes: [0xff, 0xff], at: none, sum: 0xffff + 2 },
		{ bytes: [0xff, 0xff, 0x02, 0x00], at: none, sum: 2 + 4 },
		// 0xffff + 1 = 0x10000: the carry alone is left.
		{ bytes: [0xff, 0xff, 0x01], at: none, sum: 1 + 3 },
		// Two carries: 0xffff + 0xffff = 0xffff, then + 0x8000 = 0x8000, then + 0x8001 = 0x0002.
		{ bytes: [0xff, 0xff, 0xff, 0xff, 0x00, 0x80, 0x01, 0x80], at: none, sum: 2 + 8 },
		// The four bytes of the field do not count, those on either side do.
		{ bytes: [1, 0, 0xff, 0xff, 0xff, 0xff, 2, 0], at: 2, sum: 3 + 8 },
		{ bytes: [9, 9, 9, 9, 5, 0], at: 0, sum: 5 + 6 }
	];
	for (const { bytes, at, sum } of cases)
		assert.equal(Writer.peChecksum(Uint8Array.from(bytes), at), sum, `[${bytes}] at ${at}`);
});

test('the checksum reads a view inside a larger buffer', () => {
	const bytes = Uint8Array.from([0xaa, 0xbb, 0x01, 0x02, 0xcc]).subarray(2, 4);
	assert.equal(Writer.peChecksum(bytes, 100), 0x0203);
});

// ===============================================
// ======= 3/ The export and its code ============
// ===============================================

onEach('KbdLayerDescriptor is ordinal 1 and the first code byte', (image, arch, model) => {
	assert.deepEqual(image.exports, {
		flags: 0,
		timestamp: 0,
		version: [0, 0],
		dllName: `${model.dll_name}.dll`,
		ordinalBase: 1,
		addressCount: 1,
		nameCount: 1,
		addresses: [0x1000],
		names: ['KbdLayerDescriptor'],
		ordinals: [0]
	});
});

test('the arm64 page offset spreads over immlo and immhi', () => {
	// The tables end .rdata, which starts one page after the code: with n names the
	// structure moves by whole pages, and the offset is immhi * 4 + immlo.
	const seen = new Set();
	for (const count of [0, 100, 300, 500, 700, 900, 1200, 2400]) {
		const { descriptor, sections, tables } = read(largeModel(count), 'arm64');
		assert.equal(tables.keyNames.length, count);
		const pages = descriptor.immhi * 4 + descriptor.immlo;
		assert.equal(pages, Math.floor(descriptor.tables / 0x1000) - 1);
		assert.ok(descriptor.tables > sections[1].rva);
		seen.add(`lo ${descriptor.immlo}`);
		seen.add(`hi ${descriptor.immhi}`);
	}
	for (const part of ['lo 0', 'lo 1', 'lo 2', 'lo 3', 'hi 0', 'hi 1', 'hi 2'])
		assert.ok(seen.has(part), `${part} is covered`);
});

// ==================================================
// ======= 4/ Relocations ===========================
// ==================================================

onEach('one base relocation per pointer and no other', (image, arch) => {
	// HIGHLOW (3) moves a 32-bit address, DIR64 (10) a 64-bit one.
	const type = arch === 'x64' || arch === 'arm64' ? 10 : 3;
	const moved = [];
	let lastPage = 0;
	for (const block of image.relocations) {
		assert.ok(block.page > lastPage, 'the pages ascend, one block each');
		lastPage = block.page;
		const entries = block.entries.slice();
		// ABSOLUTE (0) pads an odd count, once, at the end.
		if (entries.at(-1).type === 0) assert.deepEqual(entries.pop(), { type: 0, offset: 0 });
		assert.equal(block.entries.length, roundUp(entries.length, 2));
		for (const entry of entries) {
			assert.equal(entry.type, type);
			moved.push(block.page + entry.offset);
		}
	}
	assert.deepEqual(moved, image.pointers);
});

test('the large model has several relocation blocks, padded and not', () => {
	for (const arch of ARCHES) {
		const blocks = [1200, 1201].flatMap((count) => read(largeModel(count), arch).relocations);
		assert.ok(blocks.length >= 6, `${arch}: ${blocks.length} blocks`);
		const padded = blocks.filter((b) => b.entries.at(-1).type === 0);
		assert.ok(padded.length > 0 && padded.length < blocks.length, `${arch}: both parities`);
	}
});

test('a page full of names holds 512 relocations in x86 and 256 in the wide images', () => {
	for (const [arch, count] of [
		['x86', 512],
		['wow64', 256],
		['x64', 256],
		['arm64', 256]
	]) {
		const { relocations } = read(largeModel(), arch);
		const most = Math.max(...relocations.map((b) => b.entries.length));
		assert.equal(most, count, arch);
		assert.ok(relocations.some((b) => b.bytes === 8 + 2 * count));
	}
});

// ======================================
// ======= 5/ The entry points ==========
// ======================================

test('writeDlls gives the four images, each a plain byte array', () => {
	const dlls = Writer.writeDlls(richModel());
	assert.deepEqual(Object.keys(dlls), ['x86', 'wow64', 'x64', 'arm64']);
	for (const [arch, bytes] of Object.entries(dlls)) {
		assert.equal(Object.getPrototypeOf(bytes), Uint8Array.prototype);
		assert.equal(readImage(bytes, arch).exports.dllName, 'kbdrich1.dll');
	}
});

test('the same model gives the same bytes and is left unchanged', () => {
	// The models are frozen in depth: a write to one throws.
	assert.deepEqual(Writer.writeDlls(richModel()), Writer.writeDlls(richModel()));
	const other = Writer.writeDlls(richModel({ dll_name: 'kbdrich2' }));
	assert.notDeepEqual(other.x64, Writer.writeDlls(richModel()).x64);
});

test('an architecture Windows layouts have no image for is refused by name', () => {
	for (const arch of ['ia64', 'X64', '', undefined, 'constructor', 'toString'])
		assert.throws(() => Writer.writeImage(minimalModel(), arch), {
			name: 'ModelError',
			code: 'kbd_arch_unknown',
			path: arch
		});
	assert.equal(read(minimalModel(), 'x64').coff.machine, 0x8664);
});

test('writeDlls refuses an invalid model and accepts the nearest valid one', () => {
	for (const [changes, code, path, valid] of [
		[{ dll_name: 'kbdrich12' }, 'kbd_dll_name', 'dll_name', { dll_name: 'kbdrich1' }],
		[{ version: 2 }, 'kbd_version', 'version', { version: 1 }],
		[{ columns: [1] }, 'kbd_columns_base', 'columns[0]', { columns: [0] }]
	]) {
		assert.throws(() => Writer.writeDlls(minimalModel(changes)), {
			name: 'ModelError',
			code,
			path
		});
		assert.equal(Object.keys(Writer.writeDlls(minimalModel(valid))).length, 4);
	}
});
