// tools/test/test-mutation-kbd-dll-image-tables.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Layout DLL Reader Table Refusal Tests
 * DESCRIPTION:
 * One fault at a time in the tables of an image the writer made (a pointer, a
 * relocation, a count, a row, a dead rule, a name), and the reason reader.cjs
 * refuses it with.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const Models = require('./lib/mutation-kbd-dll-image-models.cjs');
const { altered, refused, readDll, Writer } = require('./lib/mutation-kbd-dll-image-alter.cjs');

const model = Models.richModel();
const reference = readDll(altered(model).bytes);

/** Requires the refusal after `change(view, view.fields)` on a fresh image. */
function fault(reason, where, change, arch = 'x64', options) {
	const view = altered(model, arch);
	change(view, view.fields);
	refused(view.bytes, reason, where, options);
}
const foreign = (change, arch = 'x64') => {
	const view = altered(model, arch);
	change(view, view.fields);
	return readDll(view.bytes, { foreign: true });
};

// Pointers: relocated with the width's type, inside the image, aligned.
const UNRELOCATED = 'pointer without its base relocation';
for (const arch of ['x86', 'x64']) {
	fault(UNRELOCATED, 'pDeadKey', (v, f) => v.retype(f.dead, 0), arch);
	fault(UNRELOCATED, 'pDeadKey', (v, f) => v.retype(f.dead, arch === 'x86' ? 10 : 3), arch);
}
for (const arch of ['x86', 'wow64'])
	fault('relocation on a null pointer', 'pDeadKey', (v, f) => v.set32(f.dead, 0), arch);
fault('pointer outside the image', 'pDeadKey', (v, f) => v.point(f.dead, 0x900000));
fault('pointer outside the image', 'pDeadKey', (v, f) => v.point(f.dead, -0x1000), 'x86');
fault('misaligned table', 'pDeadKey', (v, f) => v.point(f.dead, v.pointer(f.dead) + 2));
fault('misaligned table', 'pusVSCtoVK', (v, f) => v.point(f.scan, v.pointer(f.scan) + 1));
fault('misaligned table', 'pCharModifiers', (v, f) =>
	v.point(f.modifiers, v.pointer(f.modifiers) + 4)
);
fault(
	'high word of a wow64 pointer is not zero',
	'pDeadKey',
	(v, f) => v.set32(f.dead + 4, 1),
	'wow64'
);
fault('pointer outside the image', 'pDeadKey', (v, f) => v.set32(f.dead + 4, 9));
fault('misaligned KBDTABLES', undefined, (v) => {
	const at = v.at(0x1000) + 3;
	v.bytes.writeInt32LE(v.bytes.readInt32LE(at) + 4, at);
});
fault(
	'misaligned KBDTABLES',
	undefined,
	(v) => v.bytes.writeUInt32LE(v.bytes.readUInt32LE(v.at(0x1001)) + 2, v.at(0x1001)),
	'x86'
);

// KBDTABLES: the version word, the mandatory tables and the keyboard type.
const VERSION = 'KBD_VERSION is not 1';
fault(VERSION, undefined, (v, f) => v.set16(f.flags + 2, 0));
fault(VERSION, undefined, (v, f) => v.set16(f.flags + 2, 2));
fault(VERSION, undefined, (v, f) => v.set16(f.flags + 2, 2), 'x64', { foreign: true });
assert.deepEqual(
	foreign((v, f) => v.set16(f.flags + 2, 0)),
	reference
);
const MISSING = 'a mandatory table is missing';
for (const name of ['modifiers', 'wchTables', 'scan'])
	fault(MISSING, undefined, (v, f) => v.clear(f[name]));
fault(MISSING, 'pVkToBit', (v, f) => v.clear(v.pointer(f.modifiers)));

const TYPE = 'keyboard type is neither 4 nor 7 (106-key)';
const typed = (type, subtype) => (v, f) => {
	v.set32(f.type, type);
	v.set32(f.subType, subtype);
};
for (const [type, subtype] of [
	[4, 2],
	[7, 0],
	[5, 0],
	[3, 2]
]) {
	fault(TYPE, undefined, typed(type, subtype));
	assert.equal(foreign(typed(type, subtype)).keyboard_type, type);
}
const generic = altered(model);
typed(4, 0)(generic, generic.fields);
assert.deepEqual(readDll(generic.bytes).layout.keyboard_type, { type: 4, subtype: 0 });

// The VK_TO_WCHAR_TABLE list: its sizes and its terminator.
const SIZE = 'cbSize does not match nModifications';
const table = (v, index) => v.pointer(v.fields.wchTables) + index * (v.width === 8 ? 16 : 8);
for (const arch of ['x86', 'x64']) {
	fault(SIZE, 'table 0', (v) => v.set8(table(v, 0) + v.width + 1, 13), arch);
	fault(SIZE, 'table 1', (v) => v.set8(table(v, 1) + v.width, 0), arch);
	fault(
		SIZE,
		'table 1',
		(v) => {
			v.set8(table(v, 1) + v.width, 0);
			v.set8(table(v, 1) + v.width + 1, 2);
		},
		arch
	);
	for (const offset of [0, 1])
		fault(
			'table terminator carries a size',
			undefined,
			(v) => v.set8(table(v, 2) + v.width + offset, 1),
			arch
		);
}

// Modifier combinations and their columns.
const modNumber = (v, bits) => v.pointer(v.fields.modifiers) + v.width + 2 + bits;
fault('two modifier combinations share a column', undefined, (v) => v.set8(modNumber(v, 3), 0));
fault('a column no combination selects', undefined, (v) => v.set8(modNumber(v, 1), 15));
fault('more cells than columns', undefined, (v) => v.set8(modNumber(v, 8), 15));

// Ligatures: the entry size, the entries the cells name.
fault('cbLgEntry does not match nLgMax', undefined, (v, f) => v.set8(f.lgSize, 10));
const NO_TABLE = 'ligature sizes without a ligature table';
fault(NO_TABLE, undefined, (v, f) => v.clear(f.lig));
const noLigature = (change) => (v, f) => {
	v.clear(f.lig);
	change(v, f);
};
fault(
	NO_TABLE,
	undefined,
	noLigature((v, f) => v.set8(f.lgMax, 0))
);
fault(
	NO_TABLE,
	undefined,
	noLigature((v, f) => v.set8(f.lgSize, 0))
);
const NO_ENTRY = 'ligature cell without its entry';
const ligature = (v) => v.pointer(v.fields.lig);
fault(NO_ENTRY, 'vk 0x42', (v) => v.set8(ligature(v), 0x43));
fault(NO_ENTRY, 'vk 0x42', (v) => v.set16(ligature(v) + 2, 0));
fault(NO_ENTRY, 'vk 0x42', (v) => v.set8(ligature(v), 0));

// Rows: 2 + 2 * 5 bytes each; A (with its dead row), B (with its), C (with its Caps row).
const row = (v, i) => v.pointer(table(v, 0)) + 12 * i;
const unit = (v, i, column) => row(v, i) + 2 + 2 * column;
fault('a follow row without its key', 'table 0', (v) => v.set8(row(v, 0), 0xff));
fault('dead cell without its dead row', 'vk 0x41', (v) => v.set8(row(v, 1), 0x44));
fault('dead row holds a character under a live cell', undefined, (v) =>
	v.set16(unit(v, 1, 0), 0x78)
);
const CAPS = 'SGCAPS key without its Caps row';
fault(CAPS, undefined, (v) => v.set8(row(v, 5), 0x44));
const deadInCaps = (v) => v.set16(unit(v, 5, 0), 0xf001);
fault('dead cell in a Caps row', 'vk 0x43', deadInCaps);
assert.deepEqual(foreign(deadInCaps).layout.keys[2].caps_cells[0], { char: 0xf001 });
fault('dead cell without rules', undefined, (v) => v.set16(unit(v, 1, 3), 0x78));
// A table with no row after the SGCAPS key, or after the dead one.
fault(CAPS, undefined, (v) => v.set8(row(v, 5), 0));
fault('dead cell without its dead row', 'vk 0x42', (v) => v.set8(row(v, 3), 0));

// Dead keys: 8 bytes a rule (base, accent, result, flags).
const rule = (v, i) => v.pointer(v.fields.dead) + 8 * i;
const FLAGS = 'unknown dead-key flags';
fault(FLAGS, undefined, (v) => v.set16(rule(v, 0) + 6, 2));
fault(FLAGS, undefined, (v) => v.set16(rule(v, 0) + 6, 0x8001));
fault('a dead chain to no dead key', undefined, (v) => v.set16(rule(v, 1) + 4, 0x78));
const names = (v) => v.pointer(v.pointer(v.fields.namesDead));
fault('a dead name without its dead key', undefined, (v) => v.set16(names(v), 0x78));
// The second entry of the list, after the only name: a terminator of its own.
const nameList = (v, list, i) => v.pointer(v.fields[list]) + 2 * v.width * i;
for (const arch of ['x86', 'x64']) {
	fault(
		'key name without text',
		'pKeyNames',
		(v) => v.clear(nameList(v, 'names', 0) + v.width),
		arch
	);
	fault(
		'key name without text',
		'pKeyNamesExt',
		(v) => v.clear(nameList(v, 'namesExt', 0) + v.width),
		arch
	);
}
{
	const view = altered(model);
	view.set8(nameList(view, 'names', 0), 0);
	assert.deepEqual(
		readDll(view.bytes).layout.key_names,
		[
			{ sc: 0, name: 'Echap' },
			{ sc: 28, name: 'Entrée' }
		],
		'a zero scan code with a text does not end the list'
	);
}

// A string stops at 4096 units.
const long = (length) => {
	const big = Models.plainModel();
	big.key_names = [{ sc: 1, name: 'n'.repeat(length) }];
	return Writer.writeImage(big, 'x64');
};
assert.equal(readDll(long(4096)).layout.key_names[0].name, 'n'.repeat(4096));
refused(long(4097), 'unterminated string', 'pKeyNames');

console.log('[OK] kbd dll reader: pointer, table, row, dead-key and name refusals');
