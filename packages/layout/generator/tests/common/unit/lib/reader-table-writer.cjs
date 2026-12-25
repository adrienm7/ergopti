// packages/layout/generator/tests/common/unit/lib/reader-table-writer.cjs

/**
 * ==============================================================================
 * MODULE: Tables of a Hand-Made Layout Image
 * DESCRIPTION:
 * Writes the tables of kbd.h, one function a structure, in the order an image
 * holds them. The names each writer records let a test find the value to change;
 * a pointer is written as a slot, filled once every address is known.
 * ==============================================================================
 */

'use strict';

/** The labels of an image and the texts its tables point to. */
class Names {
	constructor() {
		this.labels = new Map();
		this.texts = new Map();
	}
	/** Names the place the next byte of an area takes. */
	label(area, name) {
		this.labels.set(name, area.here);
	}
	/** Writes a pointer slot; a null target is a null pointer. */
	pointer(area, name, target) {
		this.label(area, `slot:${name}`);
		area.pointer(`slot:${name}`, target);
	}
	/** The label of a text; the same text is stored once. */
	text(value) {
		if (!this.texts.has(value)) this.texts.set(value, `text:${value}`);
		return this.texts.get(value);
	}
}

/** MODIFIERS: the VK_TO_BIT pointer, wMaxModBits and the ModNumber bytes. */
function writeModifiers(area, numbers, names) {
	names.pointer(area, 'pVkToBit', 'pVkToBit');
	names.label(area, 'wMaxModBits');
	area.number(2, numbers.length - 1);
	for (const n of numbers) area.number(1, n);
}

/** VK_TO_WCHAR_TABLE: each table's rows, columns and row size, then a null entry. */
function writeCharacterTables(area, tables, names) {
	tables.forEach((one, i) => {
		names.pointer(area, `pVkToWchars@${i}`, `rows@${i}`);
		names.label(area, `sizes@${i}`);
		area.number(1, one.columns);
		area.number(1, one.size ?? 2 + 2 * one.columns);
		area.pad(area.width - 2);
	});
	names.pointer(area, `pVkToWchars@${tables.length}`, null);
	names.label(area, 'sizes@end');
	area.number(area.width, 0);
}

/** VK_TO_WCHARS: the rows of one table. */
const writeRows = (index) => (area, rows, names) => {
	rows.forEach(([vk, attributes, ...units], r) => {
		names.label(area, `row@${index}[${r}]`);
		area.number(1, vk);
		area.number(1, attributes);
		for (const unit of units) area.number(2, unit);
	});
	area.number(1, 0);
	area.pad(1);
};

/** DEADKEY: the letter, the accent, the result and the flags of each rule. */
function writeDeadKeys(area, rules, names) {
	rules.forEach(([accent, letter, result, flags], i) => {
		names.label(area, `dead[${i}]`);
		for (const word of [letter, accent, result, flags]) area.number(2, word);
	});
	area.number(4, 0);
	area.pad(4);
}

/** VSC_LPWSTR: a scan code and the pointer to its key's name. */
const writeKeyNames = (name) => (area, list, names) => {
	[...list, [0, null]].forEach(([scan, value], i) => {
		names.label(area, `${name}[${i}]`);
		area.number(1, scan);
		area.pad(area.width - 1);
		names.pointer(area, `${name}[${i}]`, value === null ? null : names.text(value));
	});
};

/** DEADKEY_LPWSTR: pointers to texts that start with their accent. */
function writeDeadNames(area, list, names) {
	[...list, null].forEach((value, i) =>
		names.pointer(area, `pKeyNamesDead[${i}]`, value === null ? null : names.text(value))
	);
}

/** The virtual key of each scan code. */
function writeScanCodes(area, list) {
	for (const vk of list) area.number(2, vk);
}

/** VSC_VK: the scan codes after an E0 or E1 prefix. */
const writeExtendedCodes = (name) => (area, list, names) => {
	[...list, [0, 0]].forEach(([scan, vk], i) => {
		names.label(area, `${name}[${i}]`);
		area.number(1, scan);
		area.pad(1);
		area.number(2, vk);
	});
};

/** LIGATURE: the key, the column and the units of each entry. */
function writeLigatures(area, { entries }, names) {
	entries.forEach(([vk, column, ...units], i) => {
		names.label(area, `ligature[${i}]`);
		area.number(1, vk);
		area.pad(1);
		for (const word of [column, ...units]) area.number(2, word);
	});
	area.number(1, 0);
	area.pad(1);
}

/** VK_TO_BIT: the modifier bit of each modifier key. */
function writeModifierBits(area, bits) {
	for (const [vk, bit] of [...bits, [0, 0]]) {
		area.number(1, vk);
		area.number(1, bit);
	}
}

/** KBDTABLES: a pointer to each table there is, the counts, the flags and the type. */
function writeKbdTables(area, { layout, present }, names) {
	const pointers = (...list) => {
		for (const name of list) names.pointer(area, name, present.has(name) ? name : null);
	};
	pointers('pCharModifiers', 'pVkToWcharTable', 'pDeadKey');
	pointers('pKeyNames', 'pKeyNamesExt', 'pKeyNamesDead', 'pusVSCtoVK');
	names.label(area, 'bMaxVSCtoVK');
	area.number(1, layout.scan ? layout.scan.length : 0);
	area.pad(area.width - 1);
	pointers('pVSCtoVK_E0', 'pVSCtoVK_E1');
	names.label(area, 'fLocaleFlags');
	area.number(4, layout.flags);
	names.label(area, 'nLgMax');
	const max = layout.ligatures ? layout.ligatures.max : 0;
	area.number(1, max);
	area.number(1, layout.ligatures ? 4 + 2 * max : 0);
	// Two bytes complete the eight that follow the pointers, at either width.
	area.pad(2);
	pointers('pLigature');
	names.label(area, 'dwType');
	area.number(4, layout.type);
	area.number(4, layout.subType);
}

/**
 * The tables of a layout, in the order an image holds them.
 * @param {object} layout - the contents (reader-layouts.cjs); a null table is left out.
 * @param {number} width - the bytes of a pointer.
 * @returns {{name: string, content: object, align: number, write: Function}[]}
 */
function tablesOf(layout, width) {
	const pointed = [
		['pCharModifiers', layout.modNumber, width, writeModifiers],
		['pVkToWcharTable', layout.tables, width, writeCharacterTables],
		['pDeadKey', layout.dead, 4, writeDeadKeys],
		['pKeyNames', layout.names, width, writeKeyNames('pKeyNames')],
		['pKeyNamesExt', layout.namesExt, width, writeKeyNames('pKeyNamesExt')],
		['pKeyNamesDead', layout.namesDead, width, writeDeadNames],
		['pusVSCtoVK', layout.scan, 2, writeScanCodes],
		['pVSCtoVK_E0', layout.e0, 2, writeExtendedCodes('e0')],
		['pVSCtoVK_E1', layout.e1, 2, writeExtendedCodes('e1')],
		['pLigature', layout.ligatures, 2, writeLigatures]
	].filter(([, content]) => content !== null);
	const rows = (layout.tables ?? []).map((one, i) => [`rows@${i}`, one.rows, 2, writeRows(i)]);
	const present = new Set(pointed.map(([name]) => name));
	return [
		...pointed,
		['pVkToBit', layout.bits, 1, writeModifierBits],
		...rows,
		['KBDTABLES', { layout, present }, width, writeKbdTables]
	].map(([name, content, align, write]) => ({ name, content, align, write }));
}

module.exports = { Names, tablesOf };
