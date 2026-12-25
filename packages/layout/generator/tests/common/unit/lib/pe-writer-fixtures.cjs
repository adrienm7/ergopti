// packages/layout/generator/tests/common/unit/lib/pe-writer-fixtures.cjs

/**
 * ==============================================================================
 * MODULE: PE Writer Test Fixtures
 * DESCRIPTION:
 * A small PE reader written from the PE/COFF specification, the kbd.h structures and
 * the VS_VERSIONINFO documentation, and the models the tests of the compiler-free
 * DLL writer read back through it. The reader uses nothing of the package, so a wrong
 * offset or constant in the writer cannot agree with itself here.
 *
 * FEATURES & RATIONALE:
 * 1. Strict: a reserved field, a padding byte or an alignment that the
 *    specification fixes is asserted while reading.
 * 2. No stray byte: every byte of the tables and the resources belongs to a
 *    structure read, or is the zero padding before the next one.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const Writer = require('../../../../src/common/kbd-dll/pe-writer.cjs');
const { assertPacked, reader } = require('./pe-writer-bytes.cjs');
const Parts = require('./pe-writer-parts.cjs');
const { readResources } = require('./pe-writer-resources.cjs');
const { readTables } = require('./pe-writer-tables.cjs');

const ARCHES = ['x86', 'wow64', 'x64', 'arm64'];

// ==============================
// ======= 1/ Whole image =======
// ==============================

/** Reads a whole image and proves its layout has no overlap and no stray byte. */
function readImage(bytes, arch) {
	const r = reader(bytes);
	const pe = { r, ...Parts.readHeaders(r) };
	pe.offset = (rva) => {
		const s = pe.sections.find((c) => rva >= c.rva && rva < c.rva + c.virtualSize);
		assert.ok(s, `RVA 0x${rva.toString(16)} is in a section`);
		return s.raw + (rva - s.rva);
	};
	const descriptor = Parts.readDescriptor(pe, arch);
	const { tables, regions, slots } = readTables(pe, arch, descriptor.tables);
	const rdata = pe.sections[1];
	const [exportRva, exportSize] = pe.directories[0];
	const exported = { name: 'exports', at: exportRva - rdata.rva, size: exportSize, align: 4 };
	assertPacked(r, rdata.raw, rdata.virtualSize, [...regions, exported], '.rdata');
	return {
		...pe,
		descriptor,
		tables,
		pointers: [...descriptor.slots, ...slots].sort((a, b) => a - b),
		exports: Parts.readExports(pe),
		relocations: Parts.readRelocations(pe),
		resources: readResources(pe)
	};
}

/** Writes and reads back one image. */
const read = (model, arch) => readImage(Writer.writeImage(model, arch), arch);

// ==============================
// ======= 2/ Models ============
// ==============================

/** Freezes a model in depth, so a writer that changes its input throws. */
function freeze(value) {
	if (value && typeof value === 'object') Object.values(value).forEach(freeze);
	return Object.freeze(value);
}

const char = (text) => ({ char: text.charCodeAt(0) });

/** The smallest useful model: one column, no key, no optional part. */
function minimalModel(changes = {}) {
	return freeze({
		format: 'ergopti-kbd-tables',
		version: 1,
		dll_name: 'kbdmin',
		layout_text: 'Mini',
		locale_name: 'fr-FR',
		lcid: '040c',
		columns: [0],
		keys: [],
		dead_keys: [],
		...changes
	});
}

/** A model with every optional part, small enough to state its tables by hand. */
function richModel(changes = {}) {
	return minimalModel({
		dll_name: 'kbdrich1',
		layout_text: 'Été Ω 漢 🎹',
		flags: ['altgr', 'lrm_rlm'],
		columns: [0, 1, 2, 6, 8],
		company: 'Société Ω',
		copyright: '© 2026',
		version_string: '2.3.4.5',
		keys: [
			{
				vk: 0x41,
				attributes: 1,
				cells: [char('a'), char('A'), null, { ligature: [0x66, 0x66, 0x69] }, null]
			},
			{
				vk: 0xdd,
				attributes: 0,
				cells: [{ dead: 0x5e }, { dead: 0xff40 }, null, char('€'), { dead: 0x2c7 }]
			},
			{
				vk: 0x32,
				attributes: 2,
				cells: [char('é'), char('2'), null, null, { ligature: [0xd83c, 0xdfb9] }],
				caps_cells: [char('É'), char('2'), null, null, null]
			},
			{ vk: 0x20, attributes: 8, cells: [char(' '), { char: 0x202f }, null, null, null] }
		],
		dead_keys: [
			{
				dead: 0x5e,
				name: 'CIRCONFLEXE',
				rules: [
					{ base: 0x65, result: 0xea },
					{ base: 0x5e, result: 0x2c7, dead: true }
				]
			},
			{ dead: 0xff40, rules: [{ base: 0x61, result: 0xe0, dead: false }] },
			{ dead: 0x2c7, name: 'HÁČEK 漢', rules: [{ base: 0x3b1, result: 0x1fb6 }] }
		],
		key_names: [
			{ sc: 0x01, name: 'ÉCHAP' },
			{ sc: 0x0e, name: '漢' }
		],
		key_names_ext: [{ sc: 0xb8, name: 'ALT DROITE' }],
		...changes
	});
}

// Enough key names for their tables to cross pages: 16 bytes a row (8 in the
// x86 image), one pointer each, after the text of the names.
const names = (count) =>
	Array.from({ length: count }, (_, i) => ({ sc: 1 + (i % 255), name: `KEY ${i}` }));
const largeModel = (count = 1200) =>
	minimalModel({ dll_name: 'kbdlarge', key_names: names(count) });

/** Models whose tables start at different offsets, so that each alignment has work to do. */
const MODELS = {
	minimal: minimalModel(),
	rich: richModel(),
	kana: minimalModel({ columns: [0, 8] }),
	'three-column': minimalModel({ columns: [0, 1, 2] }),
	'odd texts': richModel({
		key_names: [{ sc: 1, name: 'AB' }],
		key_names_ext: [{ sc: 2, name: 'A' }]
	}),
	large: largeModel()
};

/** One test per architecture, over every model; a failure names its model. */
const onEach = (label, body) => {
	for (const arch of ARCHES)
		test(`${label}, ${arch}`, () => {
			for (const [name, model] of Object.entries(MODELS))
				try {
					body(read(model, arch), arch, model);
				} catch (error) {
					error.message = `${name} model: ${error.message}`;
					throw error;
				}
		});
};

module.exports = { ARCHES, char, largeModel, minimalModel, onEach, read, readImage, richModel };
