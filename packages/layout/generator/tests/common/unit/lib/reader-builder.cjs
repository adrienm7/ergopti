// packages/layout/generator/tests/common/unit/lib/reader-builder.cjs

/**
 * ==============================================================================
 * MODULE: Builder of Hand-Made Layout Images
 * DESCRIPTION:
 * Builds a keyboard layout DLL from the PE/COFF specification and kbd.h. It
 * shares nothing with the package's own writer, so a mistake common to the
 * writer and the reader still shows. Sections, relocations, exports and the
 * descriptor's code can each be replaced, because the reader's value is in what
 * it refuses.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Image } = require('./reader-image.cjs');
const { fullLayout } = require('./reader-layouts.cjs');
const { ARCHES, Area, FLAGS, descriptorCode, relocationBlocks } = require('./reader-pe-parts.cjs');
const { Names, tablesOf } = require('./reader-table-writer.cjs');

const CODE_BYTES = 12;

/** The descriptor is the second function and the second name, at ordinal 6. */
const DEFAULT_EXPORTS = {
	base: 5,
	functions: [0x1004, 'descriptor'],
	names: [
		['Caf\u00e9', 0],
		['KbdLayerDescriptor', 1]
	]
};

/** The sections of an image: code, tables, extra ones and relocations. */
function sectionsOf(width, options) {
	const own = (name, flags, rva) => {
		const wanted = options.sections?.[name] ?? {};
		return new Area(name, wanted.flags ?? flags, wanted.rva ?? rva, width);
	};
	const text = own('.text', FLAGS.code, 0x1000);
	const rdata = own('.rdata', FLAGS.readOnlyData, 0x3000);
	const reloc = own('.reloc', FLAGS.reloc, 0x40000);
	const extra = (options.extra ?? []).map((one) => {
		const area = new Area(one.name, one.flags, one.rva, width);
		area.bytes.push(...(one.bytes ?? []));
		area.vsize = one.vsize;
		return area;
	});
	return { text, rdata, reloc, areas: [text, rdata, ...extra, reloc] };
}

/** Writes tables, each in the section and at the shift the options ask for. */
function writeTables(tables, { areas, rdata }, names, options) {
	for (const { name, content, align, write } of tables) {
		const home = options.place?.[name];
		const area = home ? areas.find((one) => one.name === home) : rdata;
		area.pad(1);
		area.align(align);
		area.pad(options.shift?.[name] ?? 0);
		names.label(area, name);
		write(area, content, names);
	}
}

/** Writes the texts the tables point to, each ended by a zero unit. */
function writeTexts(area, names) {
	for (const [value, name] of names.texts) {
		area.align(2);
		names.label(area, name);
		for (const letter of value) area.number(2, letter.charCodeAt(0));
		area.number(2, 0);
	}
}

/** Writes the export tables; returns their directory entry. */
function writeExports(area, wanted, names) {
	if (!wanted) return [0, 0];
	const addresses = wanted.names.map(([name]) => {
		const at = area.here;
		for (const letter of name) area.number(1, letter.charCodeAt(0));
		area.number(1, 0);
		return at;
	});
	const list = (label, size, values) => {
		const at = area.here;
		names.label(area, label);
		for (const value of values) area.number(size, value);
		return at;
	};
	area.align(4);
	const functions = wanted.functions.map((one) => names.labels.get(one) ?? one);
	const indexes = wanted.names.map(([, index]) => index);
	const starts = [
		list('export functions', 4, functions),
		list('export names', 4, addresses),
		list('export ordinals', 2, indexes)
	];
	area.align(4);
	const at = area.here;
	names.label(area, 'export directory');
	area.pad(16);
	for (const value of [wanted.base, functions.length, addresses.length, ...starts])
		area.number(4, value);
	return [at, area.here - at];
}

/** Fills the descriptor's code and every pointer slot; returns their relocations. */
function fillAddresses(arch, base, { text, areas }, { labels }) {
	const spec = ARCHES[arch];
	const relocations = new Map();
	const at = labels.get('descriptor');
	const code = descriptorCode(arch, at, labels.get('KBDTABLES'), base);
	text.bytes.splice(at - text.rva, CODE_BYTES, ...code);
	if (!spec.plus) {
		labels.set('slot:descriptor', at + 1);
		relocations.set('slot:descriptor', spec.reloc);
	}
	const slots = areas.flatMap((area) => area.pointers.map((one) => ({ area, ...one })));
	for (const { area, slot, target, at: offset } of slots) {
		if (target === null) continue;
		const value = Buffer.alloc(8);
		value.writeBigUInt64LE(BigInt(base + labels.get(target)));
		area.bytes.splice(offset, spec.width, ...value.subarray(0, spec.width));
		relocations.set(slot, spec.reloc);
	}
	return relocations;
}

/** The relocation blocks: those the image needs, with the changes a test asks for. */
function blocksOf(relocations, labels, options) {
	for (const [slot, type] of Object.entries(options.relocs ?? {})) {
		assert.ok(labels.has(slot), `the image has no ${slot}`);
		if (type === null) relocations.delete(slot);
		else relocations.set(slot, type);
	}
	const entries = [...relocations].map(([slot, type]) => [labels.get(slot), type]);
	return options.blocks ?? relocationBlocks(entries.sort((x, y) => x[0] - y[0]));
}

/** Writes the relocation blocks; returns their directory entry. */
function writeRelocations(area, blocks) {
	area.align(4);
	const start = area.here;
	for (const { page, size, words } of blocks) {
		area.number(4, page);
		area.number(4, size);
		for (const word of words) area.number(2, word);
	}
	const directory = [start, area.here - start];
	// Zeros after the directory: a block read there would have a size of zero.
	area.number(8, 0);
	return directory;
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
	const base = options.base ?? spec.base;
	const names = new Names();
	const sections = sectionsOf(spec.width, options);
	const { text, rdata, reloc, areas } = sections;

	// The descriptor is not at the start of its page, so its page is really computed.
	text.pad(0x10);
	names.label(text, 'descriptor');
	text.pad(CODE_BYTES + (options.codeTail ?? 4));

	const tables = tablesOf(layout, spec.width);
	const isLast = ({ name }) => name === options.last;
	const wanted = options.exports === undefined ? DEFAULT_EXPORTS : options.exports;
	const directories = Array.from({ length: 16 }, (_, i) => [0x100 + i, 0x200 + i]);
	const write = (list) => writeTables(list, sections, names, options);
	write(tables.filter((one) => !isLast(one)));
	writeTexts(rdata, names);
	directories[0] = writeExports(rdata, wanted, names);
	write(tables.filter(isLast));

	const relocations = fillAddresses(arch, base, sections, names);
	directories[5] = writeRelocations(reloc, blocksOf(relocations, names.labels, options));
	return new Image({ arch, spec, base, areas, labels: names.labels, directories });
}

module.exports = { build };
