// packages/layout/generator/tests/common/unit/lib/pe-writer-parts.cjs

/**
 * ==============================================================================
 * MODULE: PE Writer Test Image Parts
 * DESCRIPTION:
 * Reads the headers, the export, the base relocations and the machine code of a
 * keyboard DLL image, from the PE/COFF specification and the processor manuals.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { PAGE, assertPacked, reader } = require('./pe-writer-bytes.cjs');

// ==========================================
// ======= 1/ Headers and sections ==========
// ==========================================

/** The section table: 40 bytes a section. */
function readSections(r, table, count) {
	return Array.from({ length: count }, (_, i) => {
		const at = table + 40 * i;
		return {
			name: r.slice(at, 8).toString('latin1').replace(/\0+$/, ''),
			virtualSize: r.u32(at + 8),
			rva: r.u32(at + 12),
			rawSize: r.u32(at + 16),
			raw: r.u32(at + 20),
			relocationsAt: r.u32(at + 24),
			linesAt: r.u32(at + 28),
			relocationCount: r.u16(at + 32),
			lineCount: r.u16(at + 34),
			characteristics: r.u32(at + 36)
		};
	});
}

/** The headers of a PE image, every field by its name in the specification. */
function readHeaders(r) {
	const pe = r.u32(0x3c);
	const coff = pe + 4;
	const opt = coff + 20;
	const plus = r.u16(opt) === 0x20b;
	const word = plus ? 8 : 4;
	const native = plus ? r.u64 : r.u32;
	const stack = opt + 72;
	const loader = stack + 4 * word;
	const header = {
		dos: { magic: r.text(0, 1), peOffset: pe },
		signature: r.u32(pe),
		coff: {
			machine: r.u16(coff),
			sections: r.u16(coff + 2),
			timestamp: r.u32(coff + 4),
			symbolTable: r.u32(coff + 8),
			symbols: r.u32(coff + 12),
			optionalSize: r.u16(coff + 16),
			characteristics: r.u16(coff + 18)
		},
		optional: {
			magic: r.u16(opt),
			linkerMajor: r.u8(opt + 2),
			linkerMinor: r.u8(opt + 3),
			sizeOfCode: r.u32(opt + 4),
			sizeOfInitializedData: r.u32(opt + 8),
			sizeOfUninitializedData: r.u32(opt + 12),
			entryPoint: r.u32(opt + 16),
			baseOfCode: r.u32(opt + 20),
			// PE32+ has no BaseOfData: its place is the low half of ImageBase.
			baseOfData: plus ? null : r.u32(opt + 24),
			imageBase: plus ? r.u64(opt + 24) : r.u32(opt + 28),
			sectionAlignment: r.u32(opt + 32),
			fileAlignment: r.u32(opt + 36),
			osVersion: [r.u16(opt + 40), r.u16(opt + 42)],
			imageVersion: [r.u16(opt + 44), r.u16(opt + 46)],
			subsystemVersion: [r.u16(opt + 48), r.u16(opt + 50)],
			win32Version: r.u32(opt + 52),
			sizeOfImage: r.u32(opt + 56),
			sizeOfHeaders: r.u32(opt + 60),
			checksum: r.u32(opt + 64),
			subsystem: r.u16(opt + 68),
			dllCharacteristics: r.u16(opt + 70),
			stackReserve: native(stack),
			stackCommit: native(stack + word),
			heapReserve: native(stack + 2 * word),
			heapCommit: native(stack + 3 * word),
			loaderFlags: r.u32(loader),
			directoryCount: r.u32(loader + 4)
		},
		checksumAt: opt + 64
	};
	header.directories = Array.from({ length: 16 }, (_, i) => [
		r.u32(loader + 8 + 8 * i),
		r.u32(loader + 12 + 8 * i)
	]);
	const table = opt + header.coff.optionalSize;
	assert.equal(table, loader + 8 + 16 * 8, 'the section table follows the 16 directories');
	header.sections = readSections(r, table, header.coff.sections);
	header.headersEnd = table + 40 * header.sections.length;
	return header;
}

/** The PE checksum of an image: a plain sum of every other word, folded once at the end. */
function fileChecksum(bytes, checksumAt) {
	const r = reader(bytes);
	let sum = 0;
	for (let at = 0; at + 1 < r.length; at += 2) sum += r.u16(at);
	if (r.length % 2 === 1) sum += r.u8(r.length - 1);
	sum -= r.u16(checksumAt) + r.u16(checksumAt + 2);
	// End-around carry makes the sum its residue modulo 0xffff, with 0xffff for a non-zero 0.
	const folded = sum === 0 ? 0 : ((sum - 1) % 0xffff) + 1;
	return folded + r.length;
}

// ======================================
// ======= 2/ Exports, relocations ======
// ======================================

/** The export directory and the tables it points at. */
function readExports(pe) {
	const [rva, size] = pe.directories[0];
	const at = pe.offset(rva);
	const { r } = pe;
	const zstring = (stringRva) => {
		const start = pe.offset(stringRva);
		let end = start;
		while (r.u8(end) !== 0) end += 1;
		return r.slice(start, end - start).toString('latin1');
	};
	const nameRva = r.u32(at + 12);
	const directory = {
		flags: r.u32(at),
		timestamp: r.u32(at + 4),
		version: [r.u16(at + 8), r.u16(at + 10)],
		dllName: zstring(nameRva),
		ordinalBase: r.u32(at + 16),
		addressCount: r.u32(at + 20),
		nameCount: r.u32(at + 24)
	};
	// A wrong count must fail here, not read the file for minutes.
	assert.deepEqual([directory.addressCount, directory.nameCount], [1, 1], 'one export');
	const [addresses, names, ordinals] = [r.u32(at + 28), r.u32(at + 32), r.u32(at + 36)];
	directory.addresses = Array.from({ length: directory.addressCount }, (_, i) =>
		r.u32(pe.offset(addresses) + 4 * i)
	);
	const nameRvas = Array.from({ length: directory.nameCount }, (_, i) =>
		r.u32(pe.offset(names) + 4 * i)
	);
	directory.names = nameRvas.map(zstring);
	directory.ordinals = nameRvas.map((_, i) => r.u16(pe.offset(ordinals) + 2 * i));
	const parts = [
		{ name: 'directory', at: 0, size: 40, align: 4 },
		{ name: 'addresses', at: addresses - rva, size: 4 * directory.addressCount, align: 4 },
		{ name: 'names', at: names - rva, size: 4 * directory.nameCount, align: 4 },
		{ name: 'ordinals', at: ordinals - rva, size: 2 * directory.nameCount, align: 2 },
		{ name: 'DLL name', at: nameRva - rva, size: directory.dllName.length + 1, align: 1 },
		...nameRvas.map((n, i) => ({
			name: 'function name',
			at: n - rva,
			size: directory.names[i].length + 1,
			align: 1
		}))
	];
	assertPacked(r, at, size, parts, 'export directory');
	return directory;
}

/** The base relocation blocks: each a page and its entries, padding included. */
function readRelocations(pe) {
	const [rva, size] = pe.directories[5];
	const { r } = pe;
	const start = pe.offset(rva);
	const blocks = [];
	let at = start;
	while (at < start + size) {
		const page = r.u32(at);
		const bytes = r.u32(at + 4);
		assert.equal(at % 4, 0, 'a relocation block starts on a 32-bit boundary');
		assert.equal(page % PAGE, 0, 'a relocation block is for a page');
		assert.ok(bytes > 8, 'a relocation block has entries');
		const entries = [];
		for (let i = at + 8; i < at + bytes; i += 2)
			entries.push({ type: r.u16(i) >>> 12, offset: r.u16(i) & 0xfff });
		blocks.push({ page, bytes, entries });
		at += bytes;
	}
	assert.equal(at, start + size, 'the blocks fill the directory');
	return blocks;
}

// ========================================
// ======= 3/ KbdLayerDescriptor ==========
// ========================================

/** The RVA of the tables KbdLayerDescriptor returns, decoded from its machine code. */
function readDescriptor(pe, arch) {
	const text = pe.sections[0];
	const { r } = pe;
	const at = text.raw;
	const code = [...r.slice(at, text.virtualSize)];
	if (arch === 'x86' || arch === 'wow64') {
		// B8 imm32: mov eax, imm32; 99: cdq (sign-extends EAX into EDX); C3: ret.
		assert.deepEqual(
			[code[0], ...code.slice(5)],
			arch === 'x86' ? [0xb8, 0xc3] : [0xb8, 0x99, 0xc3]
		);
		return { tables: r.u32(at + 1) - pe.optional.imageBase, slots: [text.rva + 1] };
	}
	if (arch === 'x64') {
		// 48 8D 05 disp32: lea rax, [rip + disp32], rip being the next instruction; C3: ret.
		assert.deepEqual([...code.slice(0, 3), ...code.slice(7)], [0x48, 0x8d, 0x05, 0xc3]);
		return { tables: text.rva + 7 + r.slice(at, 8).readInt32LE(3), slots: [] };
	}
	assert.equal(code.length, 12);
	const [adrp, add, ret] = [r.u32(at), r.u32(at + 4), r.u32(at + 8)];
	// ADRP Xd: 1 immlo(2) 10000 immhi(19) Rd(5), here X0.
	assert.equal(BigInt(adrp) & 0x9f00001fn, 0x90000000n, 'adrp x0');
	// ADD Xd, Xn, #imm12: 1001000100 imm12 Rn(5) Rd(5), here X0, X0 and no shift.
	assert.equal(BigInt(add) & 0xffc003ffn, 0x91000000n, 'add x0, x0');
	assert.equal(ret, 0xd65f03c0, 'ret');
	const immlo = Number((BigInt(adrp) >> 29n) & 3n);
	const immhi = Number((BigInt(adrp) >> 5n) & 0x7ffffn);
	const imm12 = Number((BigInt(add) >> 10n) & 0xfffn);
	const page = text.rva - (text.rva % PAGE);
	return { tables: page + (immhi * 4 + immlo) * PAGE + imm12, slots: [], immlo, immhi, imm12 };
}

module.exports = { fileChecksum, readDescriptor, readExports, readHeaders, readRelocations };
