// tools/test/test-mutation-kbd-dll-image-edges.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Layout DLL Reader Edge Tests
 * DESCRIPTION:
 * What reader.cjs accepts at its limits: reads that end on a section's last
 * byte, lists whose entries hold one zero, an image with no character table,
 * and flag bits that mean nothing to a layout DLL.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const Models = require('./lib/mutation-kbd-dll-image-models.cjs');
const { altered, refused, readDll, Writer } = require('./lib/mutation-kbd-dll-image-alter.cjs');

const model = Models.richModel();
const reference = readDll(altered(model).bytes);
const WRITE = 0x80000000;

// Flag bit 0 is none of execute, write, initialized data or DLL.
const odd = altered(model);
odd.flags('.rdata', 0x40000041);
assert.deepEqual(readDll(odd.bytes), reference);
for (const [name, flags, reason, where] of [
	['.text', 0x40000021, 'KbdLayerDescriptor is not in code'],
	['.rdata', 0x40000001, 'pointer into uninitialized data', 'pCharModifiers']
]) {
	const view = altered(model);
	view.flags(name, flags);
	refused(view.bytes, reason, where);
}
const exe = altered(model);
exe.bytes.writeUInt16LE(0x0001, exe.pe.pe + 22);
refused(exe.bytes, 'not a DLL');
const oneByte = altered(model);
oneByte.flags('.rsrc', 0x40000040 + WRITE);
oneByte.bytes.writeUInt32LE(1, oneByte.section('.rsrc').at + 16);
refused(oneByte.bytes, 'writable section', '.rsrc');

/** The end of .rdata's initialized bytes, whose tail the writer leaves zero. */
const end = (view) => view.section('.rdata').rva + view.section('.rdata').rawSize;

for (const arch of ['x86', 'x64']) {
	// A list of one null pointer, then a scan-code table, on the last bytes.
	const view = altered(model, arch);
	view.point(view.fields.namesDead, end(view) - view.width);
	assert.deepEqual(readDll(view.bytes).layout.dead_keys[0].rules.length, 2);
	view.point(view.fields.scan, end(view) - 2 * view.u8(view.fields.scanCount));
	assert.equal(readDll(view.bytes).layout.scancodes.length, 128);
}
{
	// VK_TO_BIT's terminating pair ends the section: two one-byte reads.
	const view = altered(model);
	view.point(view.fields.modifiers, view.pointer(view.fields.modifiers));
	view.point(view.pointer(view.fields.modifiers), end(view) - 2);
	assert.deepEqual(readDll(view.bytes).layout.modifiers, []);
	// It is read byte by byte, so an odd address is as good as an even one.
	view.point(view.pointer(view.fields.modifiers), end(view) - 3);
	assert.deepEqual(readDll(view.bytes).layout.modifiers, []);
}
{
	// The E0 list's terminator ends the section, and so does a dead-key list's.
	const view = altered(model);
	view.point(view.fields.e1, end(view) - 4);
	assert.deepEqual(readDll(view.bytes).layout.e1, []);
	view.point(view.fields.dead, end(view) - 4);
	view.clear(view.fields.namesDead);
	refused(view.bytes, 'dead cell without rules');
}
{
	// KbdLayerDescriptor on the last twelve bytes of the code.
	const view = altered(model);
	const text = view.section('.text');
	const moved = text.rva + text.rawSize - 12;
	view.bytes.copy(view.bytes, view.at(moved), view.at(0x1000), view.at(0x1000) + 12);
	view.bytes.writeInt32LE(view.tables - (moved + 7), view.at(moved) + 3);
	const functions = view.pe.u32(view.at(view.pe.dir(0).rva) + 28);
	view.set32(functions, moved);
	assert.deepEqual(readDll(view.bytes), reference);
}

// A list ends only when both of its halves are zero.
const noBit = altered(model);
const toBit = noBit.pointer(noBit.pointer(noBit.fields.modifiers) + 0);
noBit.set8(toBit + 1, 0);
assert.deepEqual(readDll(noBit.bytes).layout.modifiers[0], { vk: 0x10, bit: 0 });
for (const [at, entry] of [
	[0, { sc: 0, vk: 0x15d }],
	[2, { sc: 0x10, vk: 0 }]
]) {
	const view = altered(model);
	const first = view.pointer(view.fields.e0);
	if (at === 0) view.set8(first, 0);
	else view.set16(first + 2, 0);
	const { e0 } = readDll(view.bytes).layout;
	assert.deepEqual(e0[0], entry);
	assert.equal(e0.length, reference.layout.e0.length);
}

// A VK table list that is empty: no key, and no column is needed.
const empty = altered(model);
empty.point(empty.fields.wchTables, end(empty) - 16);
assert.deepEqual(readDll(empty.bytes).layout.keys, []);
const modifiers = empty.pointer(empty.fields.modifiers);
for (let i = 0; i <= empty.u16(modifiers + empty.width); i++)
	empty.set8(modifiers + empty.width + 2 + i, 15);
assert.deepEqual(readDll(empty.bytes).layout.columns, []);

// The first table's width is checked when it is the only one.
const single = altered(model);
const second = single.pointer(single.fields.wchTables) + 16;
single.clear(second);
single.set16(second + single.width, 0);
assert.equal(readDll(single.bytes).layout.keys.length, reference.layout.keys.length);
single.set8(single.pointer(single.fields.modifiers) + single.width + 2 + 8, 15);
refused(single.bytes, 'more cells than columns');

// A KBDTABLES cut short by its section: the pointer width is still read first.
const cut = altered(model, 'x86');
cut.bytes.writeUInt32LE(cut.base + end(cut) - 8, cut.at(0x1001));
refused(cut.bytes, 'the wow64 KbdLayerDescriptor returns 32 bits, not the 64-bit KBD_LONG_POINTER');

// A dead name has the same 4096-unit limit as a key name.
const long = Models.richModel();
long.dead_keys[0].name = 'n'.repeat(4097);
refused(Writer.writeImage(long, 'x64'), 'unterminated string', 'pKeyNamesDead');

console.log('[OK] kbd dll reader: section ends, half-zero entries, empty tables, spare flags');
