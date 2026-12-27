// tools/test/lib/mutation-kbd-dll-image-alter.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Layout DLL Image Alterations
 * DESCRIPTION:
 * Finds the tables of an image the writer made, from the kbd.h structure sizes,
 * and changes single values in a copy of it (a byte, a pointer, a base
 * relocation, a section flag), so a test can hand reader.cjs exactly one fault
 * and require the reason it refuses it with.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { kbdDll } = require('../../lib/layouts/generator.cjs');
const Pe = require('./mutation-kbd-dll-image-pe.cjs');

const Writer = kbdDll('pe-writer.cjs');
const { readDll, DllError } = kbdDll('reader.cjs');

/** A writable view of one image of `model`: values, pointers and relocations. */
function altered(model, arch = 'x64') {
	const pe = Pe.open(Writer.writeImage(model, arch));
	const { bytes } = pe;
	const width = arch === 'x86' ? 4 : 8;
	const base = Number(pe.imageBase);
	const code = pe.offset(0x1000);
	const tables =
		pe.machine === 0x014c ? bytes.readUInt32LE(code + 1) - base : descriptorRva(pe, code);
	const view = {
		pe,
		bytes,
		width,
		base,
		tables,
		at: (rva) => pe.offset(rva),
		u8: (rva) => bytes[pe.offset(rva)],
		u16: (rva) => bytes.readUInt16LE(pe.offset(rva)),
		set8: (rva, v) => bytes.writeUInt8(v, pe.offset(rva)),
		set16: (rva, v) => bytes.writeUInt16LE(v, pe.offset(rva)),
		set32: (rva, v) => bytes.writeUInt32LE(v >>> 0, pe.offset(rva)),
		/** The target of the pointer slot at `rva`, or null. */
		pointer: (rva) => {
			const va = bytes.readUInt32LE(pe.offset(rva));
			const high = width === 8 ? bytes.readUInt32LE(pe.offset(rva + 4)) : 0;
			return va || high ? va + high * 0x100000000 - base : null;
		},
		/** Points the slot at an RVA, keeping its relocation. */
		point: (rva, target) => {
			const va = base + target;
			view.set32(rva, va % 0x100000000);
			if (width === 8) view.set32(rva + 4, Math.floor(va / 0x100000000));
		},
		/** Rewrites the relocation type at `rva`; type 0 drops it. */
		retype: (rva, type) => {
			const dir = pe.dir(5);
			for (let at = dir.rva; at < dir.rva + dir.size; ) {
				const start = pe.offset(at);
				const page = pe.u32(start);
				const size = pe.u32(start + 4);
				for (let e = 8; e < size; e += 2) {
					const entry = pe.u16(start + e);
					if (entry >> 12 && page + (entry & 0xfff) === rva) {
						bytes.writeUInt16LE((type << 12) | (entry & 0xfff), start + e);
						return;
					}
				}
				at += size;
			}
			assert.fail(`no relocation at 0x${rva.toString(16)}`);
		},
		/** A null slot the loader is told nothing about. */
		clear: (rva) => {
			view.retype(rva, 0);
			view.set32(rva, 0);
			if (width === 8) view.set32(rva + 4, 0);
		},
		section: (name) => pe.sections.find((s) => s.name === name),
		flags: (name, value) => bytes.writeUInt32LE(value >>> 0, view.section(name).at + 36)
	};
	view.fields = fields(view);
	return view;
}

/** KbdTables' address from the 64-bit descriptor instructions. */
function descriptorRva(pe, code) {
	if (pe.machine === 0x8664) return 0x1000 + 7 + pe.bytes.readInt32LE(code + 3);
	const adrp = pe.u32(code);
	const add = pe.u32(code + 4);
	const pages = (((adrp >>> 5) & 0x7ffff) << 2) | ((adrp >>> 29) & 3);
	return 0x1000 + pages * 4096 + ((add >>> 10) & 0xfff);
}

/** The KBDTABLES member addresses, in kbd.h order. */
function fields(view) {
	const w = view.width;
	const member = (n) => view.tables + n * w;
	const lig = view.tables + Math.ceil((10 * w + 6) / w) * w;
	return {
		modifiers: member(0),
		wchTables: member(1),
		dead: member(2),
		names: member(3),
		namesExt: member(4),
		namesDead: member(5),
		scan: member(6),
		scanCount: member(7),
		e0: member(8),
		e1: member(9),
		flags: member(10),
		lgMax: member(10) + 4,
		lgSize: member(10) + 5,
		lig,
		type: lig + w,
		subType: lig + w + 4
	};
}

/** Requires `bytes` to be refused with exactly this reason and place. */
function refused(bytes, reason, where, options) {
	assert.throws(
		() => readDll(bytes, options),
		(error) => {
			assert.ok(error instanceof DllError, `${reason}: ${error.stack}`);
			assert.equal(error.message, `kbd dll: ${reason}${where ? ` (${where})` : ''}`);
			assert.equal(error.reason, reason);
			return true;
		},
		reason
	);
}

module.exports = { altered, refused, readDll, Writer };
