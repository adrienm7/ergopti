// tools/test/lib/wine-kernel32-cases.cjs

/**
 * ==============================================================================
 * MODULE: Cases of the Completed kernel32
 * DESCRIPTION:
 * Checks that a DLL of Wine gains the names it lacks as forwards, and that its own
 * code and exports stay. test-ahk-wine-suite.cjs runs them.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { addExportForwards, readExports } = require('./pe-export-forwards.cjs');
const { FORWARDS, completeKernel32 } = require('./wine-kernel32.cjs');

/** Writes 32-bit values at offsets from a base. */
function write32(image, base, values) {
	for (const [offset, value] of Object.entries(values))
		image.writeUInt32LE(value, base + Number(offset));
}

/** A 64-bit DLL of one section that exports `Code` (an address) and `Moved` (a forward). */
function smallDll() {
	const [pe, optional, raw] = [0x80, 0x98, 0x200];
	const image = Buffer.alloc(0x400);
	image.write('Wine builtin DLL', 0x40, 'latin1');
	image.write('PE\0\0', pe, 'latin1');
	image.writeUInt16LE(1, pe + 6);
	image.writeUInt16LE(0xf0, pe + 20);
	image.writeUInt16LE(0x20b, optional);
	write32(image, 0, { 0x3c: pe });
	write32(image, optional, { 32: 0x1000, 36: 0x200, 56: 0x2000, 60: raw, 112: 0x1000, 116: 0x100 });
	write32(image, optional + 0xf0, { 8: 0x200, 12: 0x1000, 16: 0x200, 20: raw });
	write32(image, raw, { 12: 0x1040, 16: 1, 20: 2, 24: 2, 28: 0x1028, 32: 0x1030, 36: 0x1038 });
	write32(image, raw, { 0x28: 0x1180, 0x2c: 0x1060, 0x30: 0x1050, 0x34: 0x1058 });
	image.writeUInt16LE(1, raw + 0x3a);
	const texts = { 0x40: 'small.dll', 0x50: 'Code', 0x58: 'Moved', 0x60: 'other.Moved' };
	for (const [offset, text] of Object.entries(texts))
		image.write(text, raw + Number(offset), 'latin1');
	return image;
}
/** Runs every case; the first one that fails raises. */
function checkCompletedKernel32() {
	const small = smallDll();
	assert.deepEqual(Object.fromEntries(readExports(small)), { Code: 0x1180, Moved: 'other.Moved' });
	const forwarded = addExportForwards(small, { Added: 'other.Real', Code: 'other.Ignored' });
	assert.deepEqual(
		Object.fromEntries(readExports(forwarded)),
		{ Added: 'other.Real', Code: 0x1180, Moved: 'other.Moved' },
		'a missing name is forwarded; the code address and the old forward are kept'
	);
	assert.deepEqual(
		forwarded.subarray(0x200, 0x400),
		small.subarray(0x200),
		'the code did not move'
	);
	assert.equal(addExportForwards(forwarded, { Added: 'x.y' }), forwarded, 'a complete DLL is kept');
	assert.throws(() => addExportForwards(Buffer.alloc(0x400), {}), /64-bit PE/);
	const dllFolder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-kernel32-'));
	try {
		const dll = path.join(dllFolder, 'kernel32.dll');
		fs.writeFileSync(dll, small);
		completeKernel32(dll);
		const completed = fs.readFileSync(dll);
		for (const [name, target] of Object.entries(FORWARDS))
			assert.equal(readExports(completed).get(name), target);
		assert.ok(!completed.includes('Wine builtin DLL'), 'Wine would load its own copy instead');
		completeKernel32(dll);
		assert.deepEqual(fs.readFileSync(dll), completed, 'a second completion changes nothing');
		fs.writeFileSync(dll, small.fill(0, 0x40, 0x60));
		assert.throws(() => completeKernel32(dll), /not Wine's own kernel32/);
	} finally {
		fs.rmSync(dllFolder, { recursive: true, force: true });
	}
}

module.exports = { checkCompletedKernel32 };
