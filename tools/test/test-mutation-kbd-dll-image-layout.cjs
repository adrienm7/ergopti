// tools/test/test-mutation-kbd-dll-image-layout.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Layout DLL Read-Back Tests
 * DESCRIPTION:
 * The four images of a model read by reader.cjs give the model back: columns,
 * modifiers, flags, keys, dead keys, names, ligatures and scan codes, with the
 * image's machine, pointer width and descriptor, and one trace of the table
 * values that does not depend on the architecture's addresses.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const { kbdDll } = require('../lib/layouts/generator.cjs');
const Models = require('./lib/mutation-kbd-dll-image-models.cjs');
const { altered, readDll, Writer } = require('./lib/mutation-kbd-dll-image-alter.cjs');

const Model = kbdDll('model.cjs');

const SHAPES = {
	x86: { machine: 'x86', pointer: 4, wow64: false, descriptor_bits: 32 },
	wow64: { machine: 'x86', pointer: 8, wow64: true, descriptor_bits: 64 },
	x64: { machine: 'x64', pointer: 8, wow64: false, descriptor_bits: 64 },
	arm64: { machine: 'arm64', pointer: 8, wow64: false, descriptor_bits: 64 }
};

/** Every image of `model`, read; each must agree with the x64 one in its tables. */
function readAll(model) {
	const reads = {};
	for (const [arch, bytes] of Object.entries(Writer.writeDlls(model))) {
		const read = readDll(bytes, { trace: true });
		const shape = Object.fromEntries(Object.keys(SHAPES[arch]).map((k) => [k, read[k]]));
		assert.deepEqual(shape, SHAPES[arch], `${model.dll_name} ${arch}`);
		assert.equal(read.ordinal, 1);
		assert.equal(read.subsystem, 1);
		reads[arch] = read;
	}
	for (const arch of Object.keys(reads)) {
		assert.deepEqual(reads[arch].layout, reads.x64.layout, `${model.dll_name} ${arch} layout`);
		assert.deepEqual(reads[arch].trace, reads.x64.trace, `${model.dll_name} ${arch} trace`);
		assert.deepEqual(reads[arch].checks, reads.x64.checks, `${model.dll_name} ${arch} checks`);
	}
	return reads.x64;
}

const e0 = (model) => Model.e0Table(model).map(([sc, vk]) => ({ sc, vk: vk | 0x100 }));
const tenKeys = Array.from({ length: 10 }, (_, i) => ({ vk: 0x60 + i, char: 0x30 + i }));

// The rich model.
const rich = Models.richModel();
const read = readAll(rich);
const { layout } = read;
assert.equal(read.keyboard_type, 7);
assert.deepEqual(layout.keyboard_type, { type: 7, subtype: 2 });
assert.deepEqual(layout.columns, [0, 1, 2, 6, 8]);
assert.deepEqual(layout.modifiers, [
	{ vk: 0x10, bit: 1 },
	{ vk: 0x11, bit: 2 },
	{ vk: 0x12, bit: 4 },
	{ vk: 0xdf, bit: 8 }
]);
assert.equal(layout.flags, 5, 'the KBD_VERSION word is not a flag');
assert.deepEqual(layout.keys.slice(0, 3), rich.keys);
assert.ok(!('caps_cells' in layout.keys[0]));
// The system keys the layout leaves, each with its own characters.
assert.deepEqual(
	layout.keys.slice(3).map((k) => k.vk),
	[0x09, 0x6b, 0x6f, 0x6a, 0x6d, 0x08, 0x03, 0x1b, 0x0d, 0x20]
);
assert.deepEqual(layout.keys[8].cells, [{ char: 8 }, { char: 8 }, { char: 0x7f }, null, null]);
assert.deepEqual(layout.extra_tables, [
	tenKeys.map((k) => ({ vk: k.vk, attributes: 0, wch: [k.char] }))
]);
assert.deepEqual(
	layout.extra_keys,
	tenKeys.map((k) => ({ vk: k.vk, attributes: 0, cells: [{ char: k.char }] }))
);
assert.deepEqual(layout.dead_keys, rich.dead_keys);
assert.ok(!('name' in layout.dead_keys[1]));
assert.ok(!('dead' in layout.dead_keys[0].rules[0]));
assert.deepEqual(layout.key_names, rich.key_names);
assert.deepEqual(layout.key_names_ext, rich.key_names_ext);
assert.deepEqual(layout.scancodes, Model.scanTable(rich));
assert.deepEqual(layout.e0, e0(rich));
assert.deepEqual(layout.e1, [{ sc: 0x1d, vk: 0x13 }]);
assert.deepEqual(read.checks, [
	'pCharModifiers',
	'pDeadKey',
	'pKeyNames',
	'pKeyNamesDead',
	'pKeyNamesDead[0]',
	'pKeyNamesExt',
	'pKeyNamesExt[0]',
	'pKeyNames[0]',
	'pKeyNames[1]',
	'pLigature',
	'pVSCtoVK_E0',
	'pVSCtoVK_E1',
	'pVkToBit',
	'pVkToWcharTable',
	'pVkToWchars@0',
	'pVkToWchars@1',
	'pusVSCtoVK'
]);

// Every value read, in order: a change of what is read, or of its order, is a
// change of this digest.
const digest = (trace) => crypto.createHash('sha256').update(JSON.stringify(trace)).digest('hex');
assert.equal(
	digest(read.trace),
	'e9f079e1f31eb118d7b193e27ce79fa10d5702c70c5e438fdfd74a5071f7c8f7'
);
assert.ok(!('trace' in readDll(Writer.writeImage(rich, 'x64'))), 'no trace unless asked');
assert.ok(!('trace' in readDll(Writer.writeImage(rich, 'x64'), { trace: false })));

// The plain model: no optional table at all.
const plain = readAll(Models.plainModel());
assert.equal(plain.keyboard_type, 4);
assert.deepEqual(plain.layout.keyboard_type, { type: 4, subtype: 0 });
assert.deepEqual(plain.layout.columns, [0, 1]);
assert.equal(plain.layout.flags, 0);
assert.deepEqual(plain.layout.dead_keys, []);
assert.deepEqual(plain.layout.key_names, []);
assert.deepEqual(plain.layout.key_names_ext, []);
assert.deepEqual(plain.checks, [
	'pCharModifiers',
	'pKeyNames',
	'pKeyNamesExt',
	'pVSCtoVK_E0',
	'pVSCtoVK_E1',
	'pVkToBit',
	'pVkToWcharTable',
	'pVkToWchars@0',
	'pVkToWchars@1',
	'pusVSCtoVK'
]);
assert.equal(
	digest(plain.trace),
	'cd8b77afc485198f1ed1cce8cbc022c5915c5329cd30590b1b4dc071873aa85f'
);

// Thousands of rules, over several pages.
const large = Models.largeModel(2100);
assert.deepEqual(readAll(large).layout.dead_keys, large.dead_keys);

// Optional tables the header may leave null.
const bare = altered(rich);
for (const name of ['names', 'namesExt', 'e0', 'e1', 'namesDead']) bare.clear(bare.fields[name]);
const without = readDll(bare.bytes).layout;
assert.deepEqual(
	[without.key_names, without.key_names_ext, without.e0, without.e1],
	[[], [], [], []]
);
assert.ok(without.dead_keys.every((dead) => !('name' in dead)));

console.log('[OK] kbd dll reader: the four images read back to their model');
