// packages/layout/generator/tests/common/unit/lib/reader-pe-parts.cjs

/**
 * ==============================================================================
 * MODULE: Parts of a Hand-Made PE Image
 * DESCRIPTION:
 * The pieces a hand-made layout image is assembled from, written from the
 * PE/COFF specification: the section flags, the four architectures, the bytes
 * of a section, the code of KbdLayerDescriptor and the base relocation blocks.
 * Padding is 0xcc, never zero: a read of the wrong place cannot pass for a
 * terminator or a null pointer.
 * ==============================================================================
 */

'use strict';

const PADDING = 0xcc;

const FLAGS = {
	code: 0x60000020,
	readOnlyData: 0x40000040,
	writableData: 0xc0000040,
	uninitialized: 0x40000080,
	bss: 0xc0000080,
	reloc: 0x42000040
};

const ARCHES = {
	x86: { machine: 0x014c, plus: false, width: 4, base: 0x10000000, reloc: 3 },
	wow64: { machine: 0x014c, plus: false, width: 8, base: 0x10000000, reloc: 3 },
	x64: { machine: 0x8664, plus: true, width: 8, base: 0x180000000, reloc: 10 },
	arm64: { machine: 0xaa64, plus: true, width: 8, base: 0x180000000, reloc: 10 }
};

/** The bytes of one section, with the labels and pointers they hold. */
class Area {
	constructor(name, flags, rva, width) {
		Object.assign(this, { name, flags, rva, width, bytes: [], pointers: [] });
	}
	get here() {
		return this.rva + this.bytes.length;
	}
	align(size) {
		while (this.bytes.length % size) this.bytes.push(PADDING);
	}
	pad(size) {
		for (let i = 0; i < size; i++) this.bytes.push(PADDING);
	}
	number(size, value) {
		let rest = BigInt(value);
		for (let i = 0; i < size; i++) {
			this.bytes.push(Number(rest & 0xffn));
			rest >>= 8n;
		}
	}
	pointer(slot, target) {
		this.pointers.push({ slot, target, at: this.bytes.length });
		this.number(this.width, 0);
	}
}

/** The code that returns the tables' address, for each instruction set. */
function descriptorCode(arch, at, target, base) {
	const out = Buffer.alloc(12, PADDING);
	if (arch === 'x86' || arch === 'wow64') {
		out[0] = 0xb8;
		out.writeUInt32LE(base + target, 1);
		out[5] = arch === 'x86' ? 0xc3 : 0x99;
		if (arch === 'wow64') out[6] = 0xc3;
	} else if (arch === 'x64') {
		out.set([0x48, 0x8d, 0x05], 0);
		out.writeInt32LE(target - (at + 7), 3);
		out[7] = 0xc3;
	} else {
		const pages = Math.floor(target / 4096) - Math.floor(at / 4096);
		const field = (pages + 2 ** 21) % 2 ** 21;
		const low = field % 4;
		const high = Math.floor(field / 4);
		out.writeUInt32LE(0x90000000 + low * 2 ** 29 + high * 32, 0);
		out.writeUInt32LE(0x91000000 + (target % 4096) * 1024, 4);
		out.writeUInt32LE(0xd65f03c0, 8);
	}
	return out;
}

/** The base relocation blocks of a list of [rva, type], one block a page. */
function relocationBlocks(entries) {
	const pages = new Map();
	for (const [rva, type] of entries) {
		const page = rva - (rva % 4096);
		if (!pages.has(page)) pages.set(page, []);
		pages.get(page).push(type * 4096 + (rva % 4096));
	}
	return [...pages].map(([page, words]) => {
		// The specification pads a block to 32 bits with an ABSOLUTE entry.
		if (words.length % 2) words.push(0);
		return { page, size: 8 + 2 * words.length, words };
	});
}

module.exports = { ARCHES, Area, FLAGS, PADDING, descriptorCode, relocationBlocks };
