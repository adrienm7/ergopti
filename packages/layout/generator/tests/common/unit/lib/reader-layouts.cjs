// packages/layout/generator/tests/common/unit/lib/reader-layouts.cjs

/**
 * ==============================================================================
 * MODULE: Layouts of the Hand-Made Images
 * DESCRIPTION:
 * The contents a hand-made layout image is built from, and the reserved code
 * units of kbd.h. In a layout, a null table is a null pointer; every number is
 * written as kbd.h stores it, so a test reads as the table it describes.
 * ==============================================================================
 */

'use strict';

const NONE = 0xf000;
const DEAD = 0xf001;
const LIG = 0xf002;
/** The virtual key of a row that continues the one before it. */
const FOLLOW = 0xff;
const code = (text) => text.charCodeAt(0);

/** A layout with every table of kbd.h, small enough to check by eye. */
const fullLayout = () => ({
	bits: [
		[0x10, 1],
		[0x11, 2],
		[0x12, 4]
	],
	modNumber: [0, 1, 0x0f, 0x0f, 0x0f, 0x0f, 2],
	tables: [
		{
			columns: 3,
			rows: [
				[0x41, 1, code('a'), code('A'), NONE],
				[0xdd, 0, DEAD, DEAD, code('[')],
				[0xff, 0, code('^'), 0xa8, NONE],
				[0x32, 2, 0xe9, code('2'), code('~')],
				[0xff, 0, 0xc9, code('2'), NONE],
				[0x4f, 0, code('o'), code('O'), LIG]
			]
		},
		{ columns: 1, rows: [[0x60, 0, code('0')]] }
	],
	dead: [
		[code('^'), code('a'), 0xe2, 0],
		[code('^'), code('^'), 0xa8, 1],
		[0xa8, code('e'), 0xeb, 0]
	],
	names: [
		[0x01, 'Esc'],
		[0x1d, 'Ctrl']
	],
	namesExt: [[0x1c, 'Num Enter']],
	namesDead: ['^CIRCUMFLEX', '\u00a8UMLAUT'],
	scan: [0, 0x1b, 0x31],
	e0: [[0x1d, 0x01a3]],
	e1: [[0x1d, 0x0013]],
	ligatures: {
		max: 2,
		entries: [
			[0x4f, 2, code('o'), code('e')],
			[0x50, 0, code('p'), NONE]
		]
	},
	flags: 0x00010001,
	type: 4,
	subType: 0
});

/** The smallest layout a DLL can hold: one key, one column, no optional table. */
const smallLayout = () => ({
	bits: [[0x10, 1]],
	modNumber: [0],
	tables: [{ columns: 1, rows: [[0x41, 0, code('a')]] }],
	dead: null,
	names: null,
	namesExt: null,
	namesDead: null,
	scan: [0],
	e0: null,
	e1: null,
	ligatures: null,
	flags: 0x00010000,
	type: 4,
	subType: 0
});

/** The one table of a layout that has no other. */
const oneTable = (columns, ...rows) => [{ columns, rows }];

module.exports = { DEAD, FOLLOW, LIG, NONE, fullLayout, oneTable, smallLayout };
