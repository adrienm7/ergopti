// packages/layout/generator/tests/common/unit/lib/reader-fixtures.cjs

/**
 * ==============================================================================
 * MODULE: Hand-Made Keyboard Layout Images
 * DESCRIPTION:
 * A small PE image builder for the tests of the layout DLL reader, written from
 * the PE/COFF specification and kbd.h. It shares nothing with the package's own
 * writer, so a mistake common to the writer and the reader still shows.
 *
 * FEATURES & RATIONALE:
 * 1. Every table, pointer slot, row and string has a label, so a test changes
 *    one value of an image that is valid everywhere else.
 * 2. Sections, relocations, exports and the descriptor's code can each be
 *    replaced, because the reader's value is in what it refuses.
 * 3. Padding is 0xcc, never zero: a read of the wrong place cannot pass for a
 *    terminator or a null pointer.
 * 4. Reads run under a time limit: a loop that no longer ends fails its test
 *    instead of blocking the suite.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { readDll, parsePe, DllError } = require('../../../../src/common/kbd-dll/reader.cjs');

const READ_LIMIT_MS = 2000;
const PADDING = 0xcc;
const PE_AT = 0x80;
const OPT_AT = PE_AT + 24;
const RAW_AT = 0x400;
// The optional header is 8 bytes longer than usual: the section table follows its declared size.
const OPT_EXTRA = 8;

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

const NONE = 0xf000;
const DEAD = 0xf001;
const LIG = 0xf002;
const code = (text) => text.charCodeAt(0);

/** A layout with every table of kbd.h, small enough to check by eye. */
const fullLayout = () => ({
	bits: [
		[0x10, 1],
		[0x11, 2],
		[0x12, 4]
	],
	modNumber: [0, 1, 0x0f, 0x0f, 0x0f, 0x0f, 2],
	tables: [
		{
			columns: 3,
			rows: [
				[0x41, 1, code('a'), code('A'), NONE],
				[0xdd, 0, DEAD, DEAD, code('[')],
				[0xff, 0, code('^'), 0xa8, NONE],
				[0x32, 2, 0xe9, code('2'), code('~')],
				[0xff, 0, 0xc9, code('2'), NONE],
				[0x4f, 0, code('o'), code('O'), LIG]
			]
		},
		{ columns: 1, rows: [[0x60, 0, code('0')]] }
	],
	dead: [
		[code('^'), code('a'), 0xe2, 0],
		[code('^'), code('^'), 0xa8, 1],
		[0xa8, code('e'), 0xeb, 0]
	],
	names: [
		[0x01, 'Esc'],
		[0x1d, 'Ctrl']
	],
	namesExt: [[0x1c, 'Num Enter']],
	namesDead: ['^CIRCUMFLEX', '\u00a8UMLAUT'],
	scan: [0, 0x1b, 0x31],
	e0: [[0x1d, 0x01a3]],
	e1: [[0x1d, 0x0013]],
	ligatures: {
		max: 2,
		entries: [
			[0x4f, 2, code('o'), code('e')],
			[0x50, 0, code('p'), NONE]
		]
	},
	flags: 0x00010001,
	type: 4,
	subType: 0
});

/** The smallest layout a DLL can hold: one key, one column, no optional table. */
const smallLayout = () => ({
	bits: [[0x10, 1]],
	modNumber: [0],
	tables: [{ columns: 1, rows: [[0x41, 0, code('a')]] }],
	dead: null,
	names: null,
	namesExt: null,
	namesDead: null,
	scan: [0],
	e0: null,
	e1: null,
	ligatures: null,
	flags: 0x00010000,
	type: 4,
	subType: 0
});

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

/**
 * Builds an image.
 * @param {string} arch - x86, wow64, x64 or arm64.
 * @param {object} [layout] - the tables' contents; a null table is a null pointer.
 * @param {object} [options] - base: image base. sections: { name: { flags, rva } }
 *   of .text, .rdata or .reloc. extra: more sections, { name, flags, rva, bytes,
 *   vsize }. place: { table: section name }. last: the table that ends .rdata.
 *   shift: { table: padding bytes before it }. codeTail: bytes after the
 *   descriptor. relocs: { label: type, or null for none }. blocks: the relocation
 *   blocks themselves. exports: { base, functions, names }, or null.
 */
function build(arch, layout = fullLayout(), options = {}) {
	const spec = ARCHES[arch];
	const { width } = spec;
	const base = options.base ?? spec.base;
	const labels = new Map();
	const setting = (name, flags, rva) => {
		const own = options.sections?.[name] ?? {};
		return new Area(name, own.flags ?? flags, own.rva ?? rva, width);
	};
	const text = setting('.text', FLAGS.code, 0x1000);
	const rdata = setting('.rdata', FLAGS.readOnlyData, 0x3000);
	const reloc = setting('.reloc', FLAGS.reloc, 0x40000);
	const extra = (options.extra ?? []).map((one) => {
		const area = new Area(one.name, one.flags, one.rva, width);
		area.bytes.push(...(one.bytes ?? []));
		area.vsize = one.vsize;
		return area;
	});
	const areas = [text, rdata, ...extra, reloc];

	// The descriptor is not at the start of its page, so its page is really computed.
	text.pad(0x10);
	labels.set('descriptor', text.here);
	text.pad(12 + (options.codeTail ?? 4));

	const strings = new Map();
	const string = (value) => {
		if (!strings.has(value)) strings.set(value, `text:${value}`);
		return strings.get(value);
	};
	const chunks = [];
	const table = (name, content, align, write) => {
		if (content !== null) chunks.push({ name, align, write: (area) => write(area, content) });
		return content === null ? null : name;
	};
	const label = (area, name) => labels.set(name, area.here);
	const pointer = (area, name, target) => {
		label(area, `slot:${name}`);
		area.pointer(`slot:${name}`, target);
	};
	const pairs = (area, list, name) => {
		[...list, [0, 0]].forEach(([scan, vk], i) => {
			label(area, `${name}[${i}]`);
			area.number(1, scan);
			area.pad(1);
			area.number(2, vk);
		});
	};
	const named = (name) => (area, list) => {
		[...list, [0, null]].forEach(([scan, value], i) => {
			label(area, `${name}[${i}]`);
			area.number(1, scan);
			area.pad(width - 1);
			pointer(area, `${name}[${i}]`, value === null ? null : string(value));
		});
	};

	const top = {
		pCharModifiers: table('pCharModifiers', layout.modNumber, width, (area, numbers) => {
			pointer(area, 'pVkToBit', 'pVkToBit');
			label(area, 'wMaxModBits');
			area.number(2, numbers.length - 1);
			for (const n of numbers) area.number(1, n);
		}),
		pVkToWcharTable: table('pVkToWcharTable', layout.tables, width, (area, tables) => {
			tables.forEach((one, i) => {
				pointer(area, `pVkToWchars@${i}`, `rows@${i}`);
				label(area, `sizes@${i}`);
				area.number(1, one.columns);
				area.number(1, one.size ?? 2 + 2 * one.columns);
				area.pad(width - 2);
			});
			pointer(area, `pVkToWchars@${tables.length}`, null);
			label(area, 'sizes@end');
			area.number(width, 0);
		}),
		pDeadKey: table('pDeadKey', layout.dead, 4, (area, rules) => {
			rules.forEach(([accent, letter, result, flags], i) => {
				label(area, `dead[${i}]`);
				for (const word of [letter, accent, result, flags]) area.number(2, word);
			});
			area.number(4, 0);
			area.pad(4);
		}),
		pKeyNames: table('pKeyNames', layout.names, width, named('pKeyNames')),
		pKeyNamesExt: table('pKeyNamesExt', layout.namesExt, width, named('pKeyNamesExt')),
		pKeyNamesDead: table('pKeyNamesDead', layout.namesDead, width, (area, list) => {
			[...list, null].forEach((value, i) =>
				pointer(area, `pKeyNamesDead[${i}]`, value === null ? null : string(value))
			);
		}),
		pusVSCtoVK: table('pusVSCtoVK', layout.scan, 2, (area, list) => {
			for (const vk of list) area.number(2, vk);
		}),
		pVSCtoVK_E0: table('pVSCtoVK_E0', layout.e0, 2, (area, list) => pairs(area, list, 'e0')),
		pVSCtoVK_E1: table('pVSCtoVK_E1', layout.e1, 2, (area, list) => pairs(area, list, 'e1')),
		pLigature: table('pLigature', layout.ligatures, 2, (area, { entries }) => {
			entries.forEach(([vk, column, ...units], i) => {
				label(area, `ligature[${i}]`);
				area.number(1, vk);
				area.pad(1);
				for (const word of [column, ...units]) area.number(2, word);
			});
			area.number(1, 0);
			area.pad(1);
		})
	};
	table('pVkToBit', layout.bits, 1, (area, bits) => {
		for (const [vk, bit] of [...bits, [0, 0]]) {
			area.number(1, vk);
			area.number(1, bit);
		}
	});
	(layout.tables ?? []).forEach(({ rows }, t) =>
		table(`rows@${t}`, rows, 2, (area) => {
			rows.forEach(([vk, attributes, ...units], r) => {
				label(area, `row@${t}[${r}]`);
				area.number(1, vk);
				area.number(1, attributes);
				for (const unit of units) area.number(2, unit);
			});
			area.number(1, 0);
			area.pad(1);
		})
	);
	table('KBDTABLES', true, width, (area) => {
		for (const name of ['pCharModifiers', 'pVkToWcharTable', 'pDeadKey', 'pKeyNames'])
			pointer(area, name, top[name]);
		for (const name of ['pKeyNamesExt', 'pKeyNamesDead', 'pusVSCtoVK'])
			pointer(area, name, top[name]);
		label(area, 'bMaxVSCtoVK');
		area.number(1, layout.scan ? layout.scan.length : 0);
		area.pad(width - 1);
		pointer(area, 'pVSCtoVK_E0', top.pVSCtoVK_E0);
		pointer(area, 'pVSCtoVK_E1', top.pVSCtoVK_E1);
		label(area, 'fLocaleFlags');
		area.number(4, layout.flags);
		label(area, 'nLgMax');
		const max = layout.ligatures ? layout.ligatures.max : 0;
		area.number(1, max);
		area.number(1, layout.ligatures ? 4 + 2 * max : 0);
		// Two bytes complete the eight that follow the pointers, at either width.
		area.pad(2);
		pointer(area, 'pLigature', top.pLigature);
		label(area, 'dwType');
		area.number(4, layout.type);
		area.number(4, layout.subType);
	});

	const write = (chunk) => {
		const home = options.place?.[chunk.name];
		const area = home ? areas.find((one) => one.name === home) : rdata;
		area.pad(1);
		area.align(chunk.align);
		area.pad(options.shift?.[chunk.name] ?? 0);
		label(area, chunk.name);
		chunk.write(area);
	};
	const isLast = (chunk) => chunk.name === options.last;
	chunks.filter((chunk) => !isLast(chunk)).forEach(write);
	for (const [value, name] of strings) {
		rdata.align(2);
		label(rdata, name);
		for (const unit of [...value].map(code)) rdata.number(2, unit);
		rdata.number(2, 0);
	}

	// The descriptor is the second function and the second name, at ordinal 6.
	const wanted =
		options.exports === undefined
			? {
					base: 5,
					functions: [0x1004, 'descriptor'],
					names: [
						['Caf\u00e9', 0],
						['KbdLayerDescriptor', 1]
					]
				}
			: options.exports;
	const directories = Array.from({ length: 16 }, (_, i) => [0x100 + i, 0x200 + i]);
	directories[0] = [0, 0];
	if (wanted) {
		const names = wanted.names.map(([name]) => {
			const at = rdata.here;
			for (const letter of name) rdata.number(1, code(letter));
			rdata.number(1, 0);
			return at;
		});
		rdata.align(4);
		const functions = rdata.here;
		label(rdata, 'export functions');
		for (const one of wanted.functions) rdata.number(4, labels.get(one) ?? one);
		label(rdata, 'export names');
		const namesAt = rdata.here;
		for (const at of names) rdata.number(4, at);
		label(rdata, 'export ordinals');
		const ordinals = rdata.here;
		for (const [, index] of wanted.names) rdata.number(2, index);
		rdata.align(4);
		directories[0] = [rdata.here, 40];
		label(rdata, 'export directory');
		rdata.pad(16);
		for (const value of [wanted.base, wanted.functions.length, names.length])
			rdata.number(4, value);
		for (const value of [functions, namesAt, ordinals]) rdata.number(4, value);
	}
	chunks.filter(isLast).forEach(write);

	// Addresses are known: the code, the pointers and their relocations follow.
	const at = labels.get('descriptor');
	const machineCode = descriptorCode(arch, at, labels.get('KBDTABLES'), base);
	text.bytes.splice(at - text.rva, 12, ...machineCode);
	const relocations = new Map();
	if (!spec.plus) {
		labels.set('slot:descriptor', at + 1);
		relocations.set('slot:descriptor', spec.reloc);
	}
	for (const area of areas)
		for (const { slot, target, at: offset } of area.pointers) {
			if (target === null) continue;
			const value = Buffer.alloc(8);
			value.writeBigUInt64LE(BigInt(base + labels.get(target)));
			area.bytes.splice(offset, width, ...value.subarray(0, width));
			relocations.set(slot, spec.reloc);
		}
	for (const [slot, type] of Object.entries(options.relocs ?? {})) {
		assert.ok(labels.has(slot), `the image has no ${slot}`);
		if (type === null) relocations.delete(slot);
		else relocations.set(slot, type);
	}
	const entries = [...relocations].map(([slot, type]) => [labels.get(slot), type]);
	const blocks = options.blocks ?? relocationBlocks(entries.sort((x, y) => x[0] - y[0]));
	reloc.align(4);
	const start = reloc.here;
	for (const { page, size, words } of blocks) {
		reloc.number(4, page);
		reloc.number(4, size);
		for (const word of words) reloc.number(2, word);
	}
	directories[5] = [start, reloc.here - start];
	// Zeros after the directory: a block read there would have a size of zero.
	reloc.number(8, 0);

	return new Image({ arch, spec, base, areas, labels, directories });
}

/** A built image: its bytes, and precise changes to them. */
class Image {
	constructor({ arch, spec, base, areas, labels, directories }) {
		Object.assign(this, { arch, labels, areas });
		const optSize = (spec.plus ? 240 : 224) + OPT_EXTRA;
		this.opt = OPT_AT;
		this.directories = OPT_AT + (spec.plus ? 112 : 96);
		this.sectionTable = OPT_AT + optSize;
		let raw = RAW_AT;
		for (const area of areas) {
			area.raw = raw;
			raw += area.bytes.length;
		}
		const b = Buffer.alloc(raw, PADDING);
		b.writeUInt16LE(0x5a4d, 0);
		b.writeUInt32LE(PE_AT, 0x3c);
		b.writeUInt32LE(0x00004550, PE_AT);
		b.writeUInt16LE(spec.machine, PE_AT + 4);
		b.writeUInt16LE(areas.length, PE_AT + 6);
		b.writeUInt16LE(optSize, PE_AT + 20);
		b.writeUInt16LE(0x2002, PE_AT + 22);
		b.writeUInt16LE(spec.plus ? 0x20b : 0x10b, OPT_AT);
		b.writeUInt32LE(0, OPT_AT + 16);
		if (spec.plus) b.writeBigUInt64LE(BigInt(base), OPT_AT + 24);
		else b.writeUInt32LE(base, OPT_AT + 28);
		b.writeUInt16LE(1, OPT_AT + 68);
		directories.forEach(([rva, size], i) => {
			b.writeUInt32LE(rva, this.directories + 8 * i);
			b.writeUInt32LE(size, this.directories + 8 * i + 4);
		});
		areas.forEach((area, i) => {
			const header = this.sectionTable + 40 * i;
			b.fill(0, header, header + 8);
			b.write(area.name, header, 8, 'latin1');
			b.writeUInt32LE(area.vsize ?? area.bytes.length, header + 8);
			b.writeUInt32LE(area.rva, header + 12);
			b.writeUInt32LE(area.bytes.length, header + 16);
			b.writeUInt32LE(area.raw, header + 20);
			b.writeUInt32LE(area.flags, header + 36);
			b.set(area.bytes, area.raw);
		});
		this.bytes = b;
	}
	/** The RVA of a label. */
	rva(label) {
		assert.ok(this.labels.has(label), `the image has no ${label}`);
		return this.labels.get(label);
	}
	/** The file offset of a label, or of an RVA. */
	offset(label) {
		const rva = typeof label === 'number' ? label : this.rva(label);
		const area = this.areas.find((one) => rva >= one.rva && rva < one.rva + one.bytes.length);
		return area.raw + rva - area.rva;
	}
	/** Writes a value of 1, 2 or 4 bytes at a file offset. */
	put(offset, size, value) {
		this.bytes.writeUIntLE(value, offset, size);
		return this;
	}
	/** Writes a value of 1, 2 or 4 bytes, `delta` bytes after a label. */
	poke(label, delta, size, value) {
		return this.put(this.offset(label) + delta, size, value);
	}
	/** Moves the address a pointer slot holds by some bytes. */
	move(slot, delta) {
		const at = this.offset(`slot:${slot}`);
		return this.put(at, 4, this.bytes.readUInt32LE(at) + delta);
	}
	/** The file offset of a section's header. */
	header(name) {
		return this.sectionTable + 40 * this.areas.findIndex((area) => area.name === name);
	}
}

const sandbox = vm.createContext({});
const call = new vm.Script('run()');

let endless = false;

/**
 * Runs a read under the time limit, so an endless loop is a plain failure. After
 * one, the next reads fail at once: the whole suite ends within one limit.
 */
function bounded(run) {
	if (endless) throw new Error('not read: an earlier read did not end');
	sandbox.run = run;
	try {
		return call.runInContext(sandbox, { timeout: READ_LIMIT_MS });
	} catch (error) {
		endless = error.code === 'ERR_SCRIPT_EXECUTION_TIMEOUT';
		throw error;
	}
}

const read = (image, options) => bounded(() => readDll(image.bytes, options));
const parse = (image) => bounded(() => parsePe(image.bytes));

/** Asserts the whole error of a refusal, `where` included or absent. */
function refuses(run, reason, where) {
	assert.throws(
		() => bounded(run),
		(error) => {
			assert.equal(
				error.message,
				where === undefined ? `kbd dll: ${reason}` : `kbd dll: ${reason} (${where})`
			);
			assert.ok(error instanceof DllError);
			assert.equal(error.name, 'DllError');
			assert.equal(error.code, 'kbd_dll_invalid');
			assert.equal(error.reason, reason);
			return true;
		}
	);
}

const refused = (image, reason, where, options) =>
	refuses(() => readDll(image.bytes, options), reason, where);

module.exports = {
	ARCHES,
	DEAD,
	FLAGS,
	LIG,
	NONE,
	build,
	fullLayout,
	parse,
	read,
	refused,
	refuses,
	smallLayout
};
