// tools/test/test-mutation-kbd-dll-image-descriptor.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Layout DLL Reader Descriptor And Section Tests
 * DESCRIPTION:
 * The KbdLayerDescriptor code of each architecture decoded or refused one
 * instruction byte at a time, the entry point and section rules of this tool's
 * images, and what the `foreign` option accepts from another toolchain.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const Models = require('./lib/mutation-kbd-dll-image-models.cjs');
const { altered, refused, readDll } = require('./lib/mutation-kbd-dll-image-alter.cjs');

const model = Models.richModel();
const EXECUTE = 0x20000000;
const WRITE = 0x80000000;
const INITIALIZED = 0x40;

/** The image of `arch` with its code bytes changed by `change(code)`. */
function code(arch, change) {
	const view = altered(model, arch);
	const at = view.at(0x1000);
	change(view.bytes.subarray(at, at + 12), view);
	return view.bytes;
}
const poke = (arch, index, value) => code(arch, (b) => (b[index] = value));
const UNKNOWN = 'unrecognized KbdLayerDescriptor code';

refused(poke('x86', 0, 0xb9), UNKNOWN);
refused(poke('x86', 5, 0xc2), UNKNOWN);
refused(poke('wow64', 0, 0xb9), UNKNOWN);
refused(poke('wow64', 5, 0x98), UNKNOWN);
refused(poke('wow64', 6, 0xc2), UNKNOWN);
for (const index of [0, 1, 2, 7]) refused(poke('x64', index, 0x90), UNKNOWN);
for (const index of [0, 4, 8]) refused(poke('arm64', index + 3, 0x7f), UNKNOWN);
refused(poke('arm64', 0, 0x01), UNKNOWN);
refused(poke('arm64', 4, 0x20), UNKNOWN);
refused(
	code('arm64', (b) => b.writeUInt32LE(0xd65f03c1, 8)),
	UNKNOWN
);
// An x86 or ARM64 sequence is not another machine's.
refused(
	code('x64', (b) => b.set([0xb8, 0, 0, 0, 0, 0xc3])),
	UNKNOWN
);
refused(
	code('x86', (b) => b.set([0x48, 0x8d, 0x05, 0, 0, 0, 0, 0xc3])),
	UNKNOWN
);
refused(
	code('x64', (b) => {
		b.writeUInt32LE(0x90000000, 0);
		b.writeUInt32LE(0x91000000, 4);
		b.writeUInt32LE(0xd65f03c0, 8);
	}),
	UNKNOWN
);

// adrp's page count is signed, and its two halves and add's offset all count.
const arm = (immlo, immhi, low) =>
	code('arm64', (b) => {
		b.writeUInt32LE((0x90000000 | (immlo << 29) | (immhi << 5)) >>> 0, 0);
		b.writeUInt32LE((0x91000000 | (low << 10)) >>> 0, 4);
	});
const OUTSIDE = 'address outside every section';
const rvaOf = (n) => `rva 0x${n.toString(16)}`;
refused(arm(0, 0x40000, 0), OUTSIDE, rvaOf(0x1000 - 0x100000 * 4096));
refused(arm(3, 0x7ffff, 0xff0), OUTSIDE, rvaOf(0xff0));
refused(arm(3, 0x3ffff, 0), OUTSIDE, rvaOf(0x1000 + 0xfffff * 4096));

// The x64 displacement is signed and counts from the end of the lea.
refused(
	code('x64', (b) => b.writeInt32LE(-0x2007, 3)),
	'address outside every section',
	'rva 0x-1000'
);

// The descriptor's width is the tables' pointer width.
const WOW_SHORT = 'the wow64 KbdLayerDescriptor returns 32 bits, not the 64-bit KBD_LONG_POINTER';
refused(
	code('wow64', (b) => b.set([0xc3, 0x00], 5)),
	WOW_SHORT
);
refused(
	code('x86', (b) => b.set([0x99, 0xc3], 5)),
	'a 32-bit KbdLayerDescriptor returns 64 bits'
);
for (const arch of ['x86', 'wow64']) {
	const view = altered(model, arch);
	view.retype(0x1001, 0);
	refused(view.bytes, 'descriptor address not relocated');
}
{
	const view = altered(model, 'x86');
	view.retype(0x1001, 10);
	refused(view.bytes, 'descriptor address not relocated');
}

// The export: its name, and a place in an executable section.
for (const arch of ['x86', 'x64']) {
	const view = altered(model, arch);
	view.flags('.text', 0x40000040);
	refused(view.bytes, 'KbdLayerDescriptor is not in code');
}
{
	const view = altered(model);
	const at = view.bytes.indexOf('KbdLayerDescriptor\0');
	view.bytes.write('k', at, 'latin1');
	refused(view.bytes, 'KbdLayerDescriptor is not exported');
}
{
	// The function address the export table gives lies outside the image.
	const view = altered(model);
	const exportsAt = view.at(view.pe.dir(0).rva);
	const functions = view.pe.u32(exportsAt + 28);
	view.set32(functions, 0x900000);
	refused(view.bytes, 'KbdLayerDescriptor is not in code');
	view.set32(functions, view.section('.text').rva + 0x1f8);
	refused(view.bytes, 'read past initialized data', 'rva 0x11f8');
}

// A layout DLL of this tool has no entry point and no writable section.
const entry = altered(model);
entry.bytes.writeUInt32LE(0x1000, entry.pe.opt + 16);
refused(entry.bytes, 'a layout DLL has no entry point');
const reference = readDll(altered(model).bytes);
assert.deepEqual(readDll(entry.bytes, { foreign: true }), reference);
refused(entry.bytes, 'a layout DLL has no entry point', undefined, { foreign: 'yes' });

const writable = altered(model);
writable.flags('.rdata', 0x40000040 + WRITE);
refused(writable.bytes, 'writable section', '.rdata');
assert.deepEqual(readDll(writable.bytes, { foreign: true }), reference);

const emptyWritable = altered(model);
emptyWritable.flags('.rsrc', 0x40000040 + WRITE);
refused(emptyWritable.bytes, 'writable section', '.rsrc');
emptyWritable.bytes.writeUInt32LE(0, emptyWritable.section('.rsrc').at + 16);
assert.deepEqual(readDll(emptyWritable.bytes), reference, 'a writable section without bytes');

const relocations = altered(model);
relocations.flags('.reloc', 0x42000040 + WRITE);
assert.deepEqual(readDll(relocations.bytes), reference, 'the relocation section may be written');

/** An image whose dead-key pointer goes to the start of `section`. */
function deadAt(name, flags) {
	const view = altered(model);
	view.point(view.fields.dead, view.section(name).rva);
	view.flags(name, flags);
	return view.bytes;
}
const NOT_DATA = 'pointer into a code or writable section';
refused(deadAt('.reloc', 0x42000040 + WRITE), NOT_DATA, 'pDeadKey');
refused(deadAt('.text', 0x60000020), NOT_DATA, 'pDeadKey');
refused(deadAt('.text', 0x60000040), NOT_DATA, 'pDeadKey');
refused(deadAt('.rsrc', 0x40000000), 'pointer into uninitialized data', 'pDeadKey');
refused(deadAt('.rsrc', 0x40000000), 'pointer into uninitialized data', 'pDeadKey', {
	foreign: true
});

// Older SysWOW64 layouts keep their tables in the code section.
const shared = altered(model);
shared.flags('.rdata', EXECUTE + 0x40000000);
refused(shared.bytes, NOT_DATA, 'pCharModifiers');
assert.deepEqual(readDll(shared.bytes, { foreign: true }), reference);
shared.flags('.rdata', EXECUTE + 0x40000000 + INITIALIZED);
assert.deepEqual(readDll(shared.bytes, { foreign: true }), reference);

console.log('[OK] kbd dll reader: descriptor code, entry point, section rules, foreign images');
