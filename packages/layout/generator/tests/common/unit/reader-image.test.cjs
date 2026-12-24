// packages/layout/generator/tests/common/unit/reader-image.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout DLL Reader Image Tests
 * DESCRIPTION:
 * Checks what the reader accepts and refuses before the keyboard tables, on
 * hand-made images (lib/reader-fixtures.cjs):
 * 1. the headers, the sections, the base relocations and the exports;
 * 2. the instructions of KbdLayerDescriptor on x86, SysWOW64, x64 and arm64.
 * Every refusal is one fault in an image that is accepted without it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { parsePe } = require('../../../src/common/kbd-dll/reader.cjs');
const {
	FLAGS,
	build,
	fullLayout,
	parse,
	read,
	refused,
	refuses,
	smallLayout
} = require('./lib/reader-fixtures.cjs');

const PE = 0x80;
const small = (arch, options) => build(arch, smallLayout(), options);
const accepted = (image, options) => assert.equal(read(image, options).layout.keys[0].vk, 0x41);

// ===================================
// ===== 1/ The headers
// ===================================

test('a file needs the 64 bytes of an MZ header', () => {
	const header = Buffer.alloc(64);
	header.write('MZ', 0, 'latin1');
	header.writeUInt32LE(64, 0x3c);
	refuses(() => parsePe(Buffer.alloc(0)), 'no MZ header');
	refuses(() => parsePe(header.subarray(0, 63)), 'no MZ header');
	// 64 bytes are a whole MZ header: the next fault is the one named.
	refuses(() => parsePe(header), 'no PE signature');
	refused(small('x64').put(0, 2, 0x5a4e), 'no MZ header');
});

test('the PE signature and its file header must be in the file', () => {
	const image = small('x64').put(PE + 4, 2, 0x1234);
	refuses(() => parsePe(image.bytes.subarray(0, PE + 23)), 'no PE signature');
	refuses(() => parsePe(image.bytes.subarray(0, PE + 24)), 'unknown machine');
	refused(small('x64').put(PE, 4, 0x00004551), 'no PE signature');
});

test('the optional header, the directories and the section table are in the file', () => {
	for (const [arch, directories] of [
		['x86', PE + 24 + 96],
		['x64', PE + 24 + 112],
		['arm64', PE + 24 + 112]
	]) {
		// Headers alone, without exports or relocations: nothing past them is read.
		const headers = (optionalSize, sections) => {
			const image = small(arch)
				.put(PE + 20, 2, optionalSize)
				.put(PE + 6, 2, sections);
			image.bytes.fill(0, directories, directories + 16 * 8);
			return image.bytes;
		};
		const sizes = { x86: 224, x64: 240, arm64: 240 };
		const cut = (bytes, end) => refuses(() => parsePe(bytes.subarray(0, end)), 'truncated headers');
		// The section table ends the headers.
		const usual = headers(sizes[arch], 2);
		const tableEnd = PE + 24 + sizes[arch] + 2 * 40;
		for (const end of [PE + 24, PE + 25, directories, directories + 127, tableEnd - 1])
			cut(usual, end);
		assert.equal(parse({ bytes: usual.subarray(0, tableEnd) }).sections.length, 2);
		// A declared size too small for the directories does not hide their end.
		const short = headers(8, 0);
		cut(short, directories + 127);
		assert.equal(parse({ bytes: short.subarray(0, directories + 128) }).dirs.length, 16);
	}
});

test('an image is a DLL for a known machine', () => {
	refused(small('x64').put(PE + 4, 2, 0x01c4), 'unknown machine');
	// Every characteristic except IMAGE_FILE_DLL.
	refused(small('x64').put(PE + 22, 2, 0xdfff), 'not a DLL');
	accepted(small('x64').put(PE + 22, 2, 0x2000));
});

test('the optional header is the machine\u2019s own', () => {
	refused(small('x64').put(PE + 24, 2, 0x107), 'unknown optional header');
	refused(small('x86').put(PE + 24, 2, 0x107), 'unknown optional header');
	const disagree = 'machine and optional header disagree';
	refused(small('x86').put(PE + 24, 2, 0x20b), disagree);
	refused(small('x64').put(PE + 24, 2, 0x10b), disagree);
	refused(small('arm64').put(PE + 24, 2, 0x10b), disagree);
	refused(small('x64').put(PE + 4, 2, 0x014c), disagree);
});

test('a layout DLL has no entry point', () => {
	refused(small('x64').put(PE + 24 + 16, 4, 0x1010), 'a layout DLL has no entry point');
	refused(small('x86').put(PE + 24 + 16, 4, 0x1010), 'a layout DLL has no entry point');
});

test('the bytes may be any Uint8Array', () => {
	const { layout } = read({ bytes: new Uint8Array(small('x64').bytes) });
	assert.deepEqual(layout.scancodes, [0]);
});

test('parsePe gives the headers of the image', () => {
	for (const [arch, machine, plus, imageBase] of [
		['x86', 'x86', false, 0x10000000],
		['x64', 'x64', true, 0x180000000]
	]) {
		const image = small(arch).put(PE + 24 + 16, 4, 0x1234);
		const pe = parse(image);
		assert.deepEqual(
			[pe.machine, pe.plus, pe.imageBase, pe.entry, pe.subsystem],
			[machine, plus, imageBase, 0x1234, 1]
		);
		// The builder gives every unused directory its own number.
		assert.equal(pe.dirs.length, 16);
		assert.deepEqual(pe.dirs[0], { rva: image.rva('export directory'), size: 40 });
		assert.deepEqual(pe.dirs[1], { rva: 0x101, size: 0x201 });
		assert.equal(pe.dirs[5].rva, 0x40000);
		assert.deepEqual(pe.dirs[15], { rva: 0x10f, size: 0x20f });
	}
});

// ===================================
// ===== 2/ The sections
// ===================================

const twoSections = () =>
	small('x64', {
		extra: [
			{ name: 'caf\u00e9sect', flags: 0x40000040, rva: 0x50000, bytes: [1, 2, 3, 4], vsize: 8 },
			{ name: 'a\0b', flags: 0x40000040, rva: 0x60000, bytes: [5, 6, 7, 8], vsize: 2 }
		]
	});

test('a section header gives its name, sizes, addresses and flags', () => {
	const image = twoSections();
	const { sections } = parse(image);
	assert.deepEqual(
		sections.map((one) => one.name),
		['.text', '.rdata', 'caf\u00e9sect', 'a\0b', '.reloc']
	);
	const raw = image.bytes.indexOf(Buffer.from([1, 2, 3, 4]), 0x400);
	assert.deepEqual(sections[2], {
		name: 'caf\u00e9sect',
		vsize: 8,
		rva: 0x50000,
		rawSize: 4,
		raw,
		flags: 0x40000040
	});
});

test('a section covers the larger of its virtual and raw sizes', () => {
	const pe = parse(twoSections());
	const name = (rva) => pe.section(rva)?.name;
	assert.equal(name(0x4ffff), undefined);
	assert.equal(name(0x50000), 'caf\u00e9sect');
	assert.equal(name(0x50007), 'caf\u00e9sect');
	assert.equal(name(0x50008), undefined);
	assert.equal(name(0x60003), 'a\0b');
	assert.equal(name(0x60004), undefined);
});

test('an address becomes a file offset only inside initialized data', () => {
	const image = twoSections();
	const pe = parse(image);
	const raw = image.bytes.indexOf(Buffer.from([1, 2, 3, 4]), 0x400);
	assert.equal(pe.offset(0x50000, 4), raw);
	assert.equal(pe.offset(0x50003), raw + 3);
	assert.equal(pe.offset(0x50002, 2), raw + 2);
	const past = 'read past initialized data';
	refuses(() => pe.offset(0x50003, 2), past, 'rva 0x50003');
	refuses(() => pe.offset(0x50004), past, 'rva 0x50004');
	refuses(() => pe.offset(0x50008), 'address outside every section', 'rva 0x50008');
	refuses(() => pe.offset(0x50), 'address outside every section', 'rva 0x50');
});

test('the data a section declares is in the file', () => {
	const image = small('x64');
	const { sections } = parse(image);
	const { raw, rva } = sections.at(-1);
	// The relocations are read first, and their section is the file's last one.
	for (const kept of [0, 4, 7])
		refuses(
			() => parsePe(image.bytes.subarray(0, raw + kept)),
			'truncated section data',
			`rva 0x${rva.toString(16)}`
		);
	const block = image.bytes.readUInt32LE(raw + 4);
	// Half of the block's last entry.
	refuses(
		() => parsePe(image.bytes.subarray(0, raw + block - 1)),
		'truncated section data',
		`rva 0x${(rva + block - 2).toString(16)}`
	);
	assert.equal(parsePe(image.bytes.subarray(0, raw + block)).relocs.size, parse(image).relocs.size);
});

test('a table may end with its section, not after it', () => {
	const layout = { ...smallLayout(), scan: [0, 0x1b] };
	const image = () => build('x64', layout, { last: 'pusVSCtoVK' });
	assert.deepEqual(read(image()).layout.scancodes, [0, 0x1b]);
	const end = image().rva('pusVSCtoVK') + 4;
	refused(
		image().poke('bMaxVSCtoVK', 0, 1, 3),
		'address outside every section',
		`rva 0x${end.toString(16)}`
	);
	// The virtual size is larger here: the address exists, its data does not.
	const larger = image().poke('bMaxVSCtoVK', 0, 1, 3);
	larger.put(larger.header('.rdata') + 8, 4, 0x2000);
	refused(larger, 'read past initialized data', `rva 0x${end.toString(16)}`);
});

test('only .reloc may be a writable section with data', () => {
	const extra = (name, flags, bytes) =>
		small('x64', { extra: [{ name, flags, rva: 0x50000, bytes, vsize: 16 }] });
	refused(extra('.data', FLAGS.writableData, [1]), 'writable section', '.data');
	accepted(extra('.data', FLAGS.readOnlyData, [1]));
	accepted(extra('.bss', FLAGS.bss, []));
	accepted(small('x64', { sections: { '.reloc': { flags: 0xc2000040 } } }));
});

// ===================================
// ===== 3/ The base relocations
// ===================================

const relocations = (blocks) => [...parse(small('x64', { blocks })).relocs];

test('a relocation block gives the type of each address of its page', () => {
	assert.deepEqual(
		relocations([
			// The ABSOLUTE entry pads the block and relocates nothing.
			{ page: 0x3000, size: 16, words: [0xa008, 0xaffc, 0x3010, 0x0000] },
			{ page: 0x5000, size: 12, words: [0xa000, 0x0004] },
			{ page: 0x9000, size: 10, words: [0x3abc] }
		]),
		[
			[0x3008, 10],
			[0x3ffc, 10],
			[0x3010, 3],
			[0x5000, 10],
			[0x9abc, 3]
		]
	);
});

test('a relocation block holds its header and whole entries', () => {
	const bad = 'bad relocation block';
	const block = (size) => () =>
		parsePe(small('x64', { blocks: [{ page: 0x3000, size, words: [0xa000, 0xa008] }] }).bytes);
	for (const size of [0, 2, 6, 7, 9, 11]) refuses(block(size), bad);
	assert.deepEqual(relocations([{ page: 0x3000, size: 8, words: [] }]), []);
	assert.deepEqual(relocations([{ page: 0x3000, size: 10, words: [0xa004] }]), [[0x3004, 10]]);
	assert.deepEqual(relocations([]), []);
});

test('a relocation block stays inside its section', () => {
	// Two entries, then the section's last eight bytes, then nothing.
	const image = small('x64', { blocks: [{ page: 0x3000, size: 22, words: [0xa000, 0xa008] }] });
	refused(image, 'address outside every section', 'rva 0x40014');
	const header = small('x64', { blocks: [] });
	header.put(header.directories + 8 * 5, 4, 0x40004).put(header.directories + 8 * 5 + 4, 4, 8);
	refused(header, 'read past initialized data', 'rva 0x40004');
});

test('the tables and the relocations may cover several pages', () => {
	const layout = fullLayout();
	const far = build('x64', layout, { shift: { pLigature: 0x1800 } });
	const pages = new Set([...parse(far).relocs.keys()].map((rva) => rva - (rva % 0x1000)));
	assert.deepEqual([...pages], [0x3000, 0x4000]);
	assert.deepEqual(read(far), read(build('x64', layout)));
});

// ===================================
// ===== 4/ The exports
// ===================================

test('an export has the name, ordinal and address its name index selects', () => {
	const image = small('x86', {
		exports: {
			base: 7,
			functions: [0x1111, 0x1222, 'descriptor'],
			names: [
				['KbdLayerDescriptor', 2],
				['caf\u00e9', 0],
				['z', 1]
			]
		}
	});
	assert.deepEqual(parse(image).exports, [
		{ name: 'KbdLayerDescriptor', ordinal: 9, rva: 0x1010 },
		{ name: 'caf\u00e9', ordinal: 7, rva: 0x1111 },
		{ name: 'z', ordinal: 8, rva: 0x1222 }
	]);
	assert.equal(read(image).ordinal, 9);
});

test('a layout DLL exports KbdLayerDescriptor by name', () => {
	const missing = 'KbdLayerDescriptor is not exported';
	const only = (names) => small('x64', { exports: { base: 1, functions: ['descriptor'], names } });
	assert.deepEqual(parse(small('x64', { exports: null })).exports, []);
	refused(small('x64', { exports: null }), missing);
	refused(only([]), missing);
	refused(only([['KbdLayerDescripto', 0]]), missing);
	refused(only([['KbdLayerDescriptor2', 0]]), missing);
	accepted(only([['KbdLayerDescriptor', 0]]));
});

test('a name index past the function table is refused', () => {
	// The builder writes two functions: index 1 is the last one.
	accepted(small('x64').poke('export ordinals', 2, 2, 1));
	refused(small('x64').poke('export ordinals', 0, 2, 2), 'export index out of range');
	refused(small('x64').poke('export ordinals', 0, 2, 3), 'export index out of range');
});

test('an export name ends inside its own section', () => {
	const fault = 'unterminated export name';
	const named = (bytes) => {
		const extra = [{ name: '.names', flags: FLAGS.readOnlyData, rva: 0x50000, bytes }];
		return small('x64', { extra }).poke('export names', 0, 4, 0x50000);
	};
	// The zero byte may be the section's last one.
	assert.equal(parse(named([0x41, 0x42, 0])).exports[0].name, 'AB');
	// Here the next zero byte belongs to the section that follows in the file.
	refused(named([0x41, 0x42]), fault, 'rva 0x50000');
	// Here the file itself ends before any zero byte.
	const image = named([0x41, 0x42]);
	const end = image.offset(0x50000) + 2;
	refuses(
		() => {
			const cut = Buffer.from(image.bytes.subarray(0, end));
			// No relocations: their section is no longer in the file.
			cut.fill(0, image.directories + 8 * 5, image.directories + 8 * 6);
			return parsePe(cut);
		},
		fault,
		'rva 0x50000'
	);
});

test('the export directory and its names stay inside the sections', () => {
	const image = small('x64');
	image.put(image.directories, 4, 0x2000);
	refused(image, 'address outside every section', 'rva 0x2000');
	refused(
		small('x64').poke('export names', 0, 4, 0x2222),
		'address outside every section',
		'rva 0x2222'
	);
});

// ===================================
// ===== 5/ KbdLayerDescriptor
// ===================================

const BITS = { x86: 32, wow64: 64, x64: 64, arm64: 64 };
const ARCH_NAMES = Object.keys(BITS);
const UNKNOWN = 'unrecognized KbdLayerDescriptor code';

test('KbdLayerDescriptor must be in a code section', () => {
	const fault = 'KbdLayerDescriptor is not in code';
	refused(small('x64').poke('export functions', 4, 4, 0x2000), fault);
	refused(small('x64', { sections: { '.text': { flags: FLAGS.readOnlyData } } }), fault);
	accepted(small('x64', { sections: { '.text': { flags: 0x20000000 } } }));
});

test('KbdLayerDescriptor has its 12 bytes in the file', () => {
	accepted(small('x64', { codeTail: 0 }));
	const cut = small('x64', { codeTail: 0 });
	cut.put(cut.header('.text') + 16, 4, 0x10 + 11);
	refused(cut, 'read past initialized data', 'rva 0x1010');
});

test('each byte of the x86, SysWOW64 and x64 instructions counts', () => {
	for (const [arch, offsets] of [
		['x86', [0, 5]],
		['wow64', [0, 5, 6]],
		['x64', [0, 1, 2, 7]]
	]) {
		accepted(small(arch));
		for (const offset of offsets) {
			const image = small(arch);
			const old = image.bytes[image.offset('descriptor') + offset];
			refused(image.poke('descriptor', offset, 1, old ^ 1), UNKNOWN);
			// 0x90 is a no-operation: the function would run on past its end.
			refused(small(arch).poke('descriptor', offset, 1, 0x90), UNKNOWN);
		}
	}
});

test('the instructions of another machine are refused', () => {
	const codeOf = (arch) => {
		const image = small(arch);
		const at = image.offset('descriptor');
		return image.bytes.subarray(at, at + 12);
	};
	for (const arch of ARCH_NAMES)
		for (const other of ARCH_NAMES) {
			if (arch === other || (arch === 'x86' && other === 'wow64')) continue;
			if (arch === 'wow64' && other === 'x86') continue;
			const image = small(arch);
			codeOf(other).copy(image.bytes, image.offset('descriptor'));
			refused(image, UNKNOWN);
		}
});

test('the x86 table address carries a 32-bit relocation', () => {
	const fault = 'descriptor address not relocated';
	for (const arch of ['x86', 'wow64']) {
		refused(small(arch, { relocs: { 'slot:descriptor': null } }), fault);
		refused(small(arch, { relocs: { 'slot:descriptor': 10 } }), fault);
		accepted(small(arch, { relocs: { 'slot:descriptor': 3 } }));
	}
});

test('the descriptor is as wide as the table pointers', () => {
	const cut = small('wow64').poke('descriptor', 5, 2, 0x90c3);
	refused(cut, 'the wow64 KbdLayerDescriptor returns 32 bits, not the 64-bit KBD_LONG_POINTER');
	const long = small('x86').poke('descriptor', 5, 2, 0xc399);
	refused(long, 'a 32-bit KbdLayerDescriptor returns 64 bits');
	for (const arch of ARCH_NAMES) assert.equal(read(small(arch)).descriptor_bits, BITS[arch], arch);
});

test('the x64 displacement goes both ways', () => {
	accepted(small('x64'));
	accepted(small('x64', { sections: { '.text': { rva: 0x20000 } } }));
	// One byte off its target, the table is no longer aligned.
	const image = small('x64');
	const at = image.offset('descriptor') + 3;
	image.put(at, 4, image.bytes.readUInt32LE(at) + 1);
	refused(image, 'misaligned KBDTABLES');
});

test('the arm64 page delta covers every bit, forwards and backwards', () => {
	// Pages between the code and the tables: each low bit, each high bit, both signs.
	for (const pages of [1, 2, 3, 4, 5, 0x100, 0x12345, 0x3ffff, 0x40000, 0x7fff0])
		accepted(
			small('arm64', {
				sections: {
					'.text': { rva: 0x1000 },
					'.rdata': { rva: 0x1000 + pages * 0x1000 },
					'.reloc': { rva: 0x7fffa000 }
				}
			})
		);
	for (const pages of [1, 2, 3, 4, 5, 0x100, 0x12345, 0x3ffff, 0x40000, 0x7fff0])
		accepted(
			small('arm64', {
				sections: {
					'.text': { rva: 0x1000 + pages * 0x1000 },
					'.rdata': { rva: 0x1000 },
					'.reloc': { rva: 0x7fffa000 }
				}
			})
		);
});

test('the arm64 page offset is an unsigned 12-bit number', () => {
	// Tables at the start, the middle and the end of a page.
	for (const wanted of [0x000, 0x008, 0x7f8, 0x800, 0xff8]) {
		const start = small('arm64').rva('KBDTABLES') % 0x1000;
		const shift = (wanted - start + 0x1000) % 0x1000;
		const image = small('arm64', { shift: { KBDTABLES: shift } });
		assert.equal(image.rva('KBDTABLES') % 0x1000, wanted);
		accepted(image);
	}
});

test('every fixed bit of the arm64 instructions is checked', () => {
	const bits = (from, to) => Array.from({ length: to - from + 1 }, (_, i) => from + i);
	const flipped = (word, bit) => {
		const image = small('arm64');
		const at = image.offset('descriptor') + 4 * word;
		const old = image.bytes.readUInt32LE(at);
		const set = Math.floor(old / 2 ** bit) % 2 === 1;
		return image.put(at, 4, set ? old - 2 ** bit : old + 2 ** bit);
	};
	// ADRP x0: bit 31, the opcode in 24-28 and the register in 0-4.
	for (const bit of [...bits(0, 4), ...bits(24, 28), 31]) refused(flipped(0, bit), UNKNOWN);
	// ADD x0, x0, #imm12: everything but the immediate in 10-21.
	for (const bit of [...bits(0, 9), ...bits(22, 31)]) refused(flipped(1, bit), UNKNOWN);
	// RET has no operand here.
	for (const bit of bits(0, 31)) refused(flipped(2, bit), UNKNOWN);
	// The lowest bit of each immediate only moves the address.
	refused(flipped(1, 10), 'misaligned KBDTABLES');
	const image = flipped(0, 29);
	const slot = image.rva('KBDTABLES') + 0x1000;
	refused(image, 'address outside every section', `rva 0x${slot.toString(16)}`);
});
