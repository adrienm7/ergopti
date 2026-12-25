// packages/layout/generator/tests/common/unit/lib/pe-writer-tables.cjs

/**
 * ==============================================================================
 * MODULE: PE Writer Test Keyboard Tables
 * DESCRIPTION:
 * Follows KBDTABLES and every table it points at with C's natural alignment, from
 * the declarations of kbd.h: pointers of 4 bytes, or 8 in the 64-bit images and in
 * the wow64 one, whose high half is zero.
 *
 * FEATURES & RATIONALE:
 * 1. Accounting: each structure read is recorded as a region and each pointer as a
 *    slot, so a test can prove that no byte is stray and that the base relocations
 *    are exactly the pointers.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { assertZero, roundUp } = require('./pe-writer-bytes.cjs');

// The offsets in KBDTABLES after its seven leading pointers, by pointer width.
const LAYOUT = {
	4: { max: 28, e0: 32, e1: 36, flags: 40, ligature: 48, type: 52, size: 60 },
	8: { max: 56, e0: 64, e1: 72, flags: 80, ligature: 88, type: 96, size: 104 }
};

/** Reads pointers, rows and texts by RVA, and records each one it reads. */
function walker(pe, width) {
	const { r } = pe;
	const regions = [];
	const slots = [];
	const region = (name, rva, size, align) =>
		regions.push({ name, at: rva - pe.sections[1].rva, size, align });
	const pointer = (rva) => {
		const at = pe.offset(rva);
		const va = width === 4 ? r.u32(at) : r.u64(at);
		if (va === 0) return null;
		slots.push(rva);
		return va - pe.optional.imageBase;
	};
	const pad = (rva, size) => assertZero(r.slice(pe.offset(rva), size), 'structure padding');
	/**
	 * Reads the rows of a table up to the all-zero one that ends every kbd.h
	 * table: `key` reads the field that is zero there only. A null table has none.
	 */
	const rows = ({ name, size, align, key = r.u8 }, rva, read) => {
		if (rva === null) return null;
		assert.ok(size > 0, `${name}: a row has a size`);
		const out = [];
		let at = rva;
		while (key(pe.offset(at)) !== 0) {
			out.push(read(pe.offset(at), at));
			at += size;
		}
		pad(at, size);
		region(name, rva, at + size - rva, align);
		return out;
	};
	const text = (name, rva) => {
		let count = 0;
		while (r.u16(pe.offset(rva) + 2 * count) !== 0) count += 1;
		region(name, rva, 2 * count + 2, 2);
		return r.text(pe.offset(rva), count);
	};
	return { r, width, offset: pe.offset, regions, slots, region, pointer, pad, rows, text };
}

/** MODIFIERS (pVkToBit, wMaxModBits, ModNumber[wMaxModBits + 1]) and its VK_TO_BIT rows. */
function readModifiers(w, rva) {
	const { r, width } = w;
	const at = w.offset(rva);
	const bits = w.pointer(rva);
	const count = r.u16(at + width) + 1;
	w.region('MODIFIERS', rva, roundUp(width + 2 + count, width), width);
	return {
		modNumbers: [...r.slice(at + width + 2, count)],
		modifiers: w.rows({ name: 'VK_TO_BIT', size: 2, align: 1 }, bits, (o) => [r.u8(o), r.u8(o + 1)])
	};
}

/** VK_TO_WCHAR_TABLE (pVkToWchars, nModifications, cbSize) and the rows of each table. */
function readCharacters(w, rva) {
	const { r, width } = w;
	const shape = { name: 'VK_TO_WCHAR_TABLE', size: 2 * width, align: width, key: r.u32 };
	const tables = w.rows(shape, rva, (o, entry) => {
		w.pad(entry + width + 2, width - 2);
		return { rva: w.pointer(entry), columns: r.u8(o + width), size: r.u8(o + width + 1) };
	});
	return tables.map(({ rva: table, columns, size }) => ({
		columns,
		size,
		rows: w.rows({ name: 'VK_TO_WCHARS', size, align: 2 }, table, (o) => [
			r.u8(o),
			r.u8(o + 1),
			...Array.from({ length: columns }, (_, i) => r.u16(o + 2 + 2 * i))
		])
	}));
}

/** DEADKEY: dwBoth (the accent high, the base low), wchComposed, uFlags. */
function readDeadKeys({ r, rows }, rva) {
	return rows({ name: 'DEADKEY', size: 8, align: 4, key: r.u32 }, rva, (o) => [
		r.u16(o + 2),
		r.u16(o),
		r.u16(o + 4),
		r.u16(o + 6)
	]);
}

/** VSC_LPWSTR: vsc, pwsz. */
function readKeyNames(w, name, rva) {
	const { r, width } = w;
	return w.rows({ name, size: 2 * width, align: width }, rva, (o, entry) => {
		w.pad(entry + 1, width - 1);
		return [r.u8(o), w.text(`${name} text`, w.pointer(entry + width))];
	});
}

/** DEADKEY_LPWSTR: pointers to the dead character followed by its name. */
function readDeadNames(w, rva) {
	const shape = { name: 'dead key names', size: w.width, align: w.width, key: w.r.u32 };
	return w.rows(shape, rva, (_, entry) => w.text('dead key name', w.pointer(entry)));
}

/** VSC_VK: Vsc, one padding byte, Vk. */
function readPrefixed({ r, rows, pad }, name, rva) {
	return rows({ name, size: 4, align: 2 }, rva, (o, entry) => {
		pad(entry + 1, 1);
		return [r.u8(o), r.u16(o + 2)];
	});
}

/** LIGATURE: VirtualKey, one padding byte, ModificationNumber, wch[nLgMax]. */
function readLigatures({ r, rows, pad }, rva, units, size) {
	return rows({ name: 'LIGATURE', size, align: 2 }, rva, (o, entry) => {
		pad(entry + 1, 1);
		return [r.u8(o), r.u16(o + 2), Array.from({ length: units }, (_, i) => r.u16(o + 4 + 2 * i))];
	});
}

/** KBDTABLES and all it points at. */
function readTables(pe, arch, rva) {
	const width = arch === 'x86' ? 4 : 8;
	const w = walker(pe, width);
	const { r } = w;
	const o = LAYOUT[width];
	const at = pe.offset(rva);
	const p = Array.from({ length: 7 }, (_, i) => w.pointer(rva + width * i));
	w.region('KBDTABLES', rva, o.size, width);
	w.pad(rva + o.max + 1, o.e0 - o.max - 1);
	w.pad(rva + o.flags + 6, 2);
	const scanCount = r.u8(at + o.max);
	const ligatureUnits = r.u8(at + o.flags + 4);
	const ligatureSize = r.u8(at + o.flags + 5);
	w.region('scan codes', p[6], 2 * scanCount, 2);
	const tables = {
		scanCount,
		localeFlags: r.u32(at + o.flags),
		ligatureUnits,
		ligatureSize,
		type: r.u32(at + o.type),
		subtype: r.u32(at + o.type + 4),
		...readModifiers(w, p[0]),
		characters: readCharacters(w, p[1]),
		deadKeys: readDeadKeys(w, p[2]),
		keyNames: readKeyNames(w, 'key names', p[3]),
		keyNamesExt: readKeyNames(w, 'extended key names', p[4]),
		deadNames: readDeadNames(w, p[5]),
		scan: Array.from({ length: scanCount }, (_, i) => r.u16(pe.offset(p[6]) + 2 * i)),
		e0: readPrefixed(w, 'E0 scan codes', w.pointer(rva + o.e0)),
		e1: readPrefixed(w, 'E1 scan codes', w.pointer(rva + o.e1)),
		ligatures: readLigatures(w, w.pointer(rva + o.ligature), ligatureUnits, ligatureSize)
	};
	return { tables, regions: w.regions, slots: w.slots };
}

module.exports = { readTables };
