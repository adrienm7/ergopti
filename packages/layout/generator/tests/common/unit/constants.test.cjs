// packages/layout/generator/tests/common/unit/constants.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Layout DLL Constants Tests
 * DESCRIPTION:
 * Pins the numbers a layout DLL is made of against Microsoft's published
 * virtual-key codes, kbd.h values and set 1 scan codes, written out here by
 * code so that a wrong value in the module cannot agree with itself.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const C = require('../../../src/common/kbd-dll/constants.cjs');

// The Virtual-Key Codes reference: a first code, then the names that follow it
// one code apart. A dot is a code the reference leaves unassigned or unnamed here.
const VIRTUAL_KEYS = [
	[0x03, 'CANCEL'],
	[0x08, 'BACK TAB . . CLEAR RETURN'],
	[0x10, 'SHIFT CONTROL MENU PAUSE CAPITAL KANA IME_ON JUNJA FINAL KANJI IME_OFF ESCAPE'],
	[0x1c, 'CONVERT NONCONVERT ACCEPT MODECHANGE'],
	[0x20, 'SPACE PRIOR NEXT END HOME LEFT UP RIGHT DOWN'],
	[0x29, 'SELECT PRINT EXECUTE SNAPSHOT INSERT DELETE HELP'],
	[0x30, '0 1 2 3 4 5 6 7 8 9'],
	[0x41, 'A B C D E F G H I J K L M N O P Q R S T U V W X Y Z'],
	[0x5b, 'LWIN RWIN APPS . SLEEP'],
	[0x60, 'NUMPAD0 NUMPAD1 NUMPAD2 NUMPAD3 NUMPAD4 NUMPAD5 NUMPAD6 NUMPAD7 NUMPAD8 NUMPAD9'],
	[0x6a, 'MULTIPLY ADD SEPARATOR SUBTRACT DECIMAL DIVIDE'],
	[0x70, 'F1 F2 F3 F4 F5 F6 F7 F8 F9 F10 F11 F12'],
	[0x7c, 'F13 F14 F15 F16 F17 F18 F19 F20 F21 F22 F23 F24'],
	[0x90, 'NUMLOCK SCROLL OEM_NEC_EQUAL OEM_FJ_MASSHOU OEM_FJ_TOUROKU OEM_FJ_LOYA OEM_FJ_ROYA'],
	[0xa0, 'LSHIFT RSHIFT LCONTROL RCONTROL LMENU RMENU'],
	[0xa6, 'BROWSER_BACK BROWSER_FORWARD BROWSER_REFRESH BROWSER_STOP BROWSER_SEARCH'],
	[0xab, 'BROWSER_FAVORITES BROWSER_HOME VOLUME_MUTE VOLUME_DOWN VOLUME_UP'],
	[0xb0, 'MEDIA_NEXT_TRACK MEDIA_PREV_TRACK MEDIA_STOP MEDIA_PLAY_PAUSE'],
	[0xb4, 'LAUNCH_MAIL LAUNCH_MEDIA_SELECT LAUNCH_APP1 LAUNCH_APP2'],
	[0xba, 'OEM_1 OEM_PLUS OEM_COMMA OEM_MINUS OEM_PERIOD OEM_2 OEM_3 ABNT_C1 ABNT_C2'],
	[0xdb, 'OEM_4 OEM_5 OEM_6 OEM_7 OEM_8'],
	[0xe1, 'OEM_AX OEM_102 ICO_HELP ICO_00 PROCESSKEY ICO_CLEAR PACKET'],
	[0xe9, 'OEM_RESET OEM_JUMP OEM_PA1 OEM_PA2 OEM_PA3 OEM_WSCTRL OEM_CUSEL OEM_ATTN'],
	[0xf1, 'OEM_FINISH OEM_COPY OEM_AUTO OEM_ENLW OEM_BACKTAB'],
	[0xf6, 'ATTN CRSEL EXSEL EREOF PLAY ZOOM NONAME PA1 OEM_CLEAR']
];

// Set 1 scan codes 0x00-0x7f of kbd.h's type 4 table, sixteen a row. FF is no
// key; the flags are E (extended) 0x100, M (multi VK) 0x200, S (special) 0x400
// and N (keypad) 0x800, added into the hex word.
const SCANCODES = `
	FF 1B 31 32 33 34 35 36 37 38 39 30 BD BB 08 09
	51 57 45 52 54 59 55 49 4F 50 DB DD 0D A2 41 53
	44 46 47 48 4A 4B 4C BA DE C0 A0 DC 5A 58 43 56
	42 4E 4D BC BE BF 1A1 26A A4 20 14 70 71 72 73 74
	75 76 77 78 79 390 291 C24 C26 C21 6D C25 C0C C27 6B C23
	C28 C22 C2D C2E 2C FF E2 7A 7B 0C EE F1 EA F9 F5 F3
	FF FF FB 2F 7C 7D 7E 7F 80 81 82 83 84 85 86 ED
	FF E9 FF C1 FF FF 87 FF FF FF FF EB 09 FF C2 EC
`;

// The E0-prefixed keys as scan code, virtual key.
const E0_KEYS = `
	10:B1 19:B0 1D:A3 20:AD 21:B7 22:B3 24:B2 2E:AE 30:AF 32:AC 35:6F 37:2C 38:A5
	47:24 48:26 49:21 4B:25 4D:27 4F:23 50:28 51:22 52:2D 53:2E 5B:5B 5C:5C 5D:5D
	5F:5F 65:AA 66:AB 67:A8 68:A9 69:A7 6A:A6 6B:B6 6C:B4 6D:B5 1C:0D 46:03
`;

const words = (table) => table.trim().split(/\s+/);

test('every virtual key has its published code', () => {
	const expected = {};
	for (const [first, names] of VIRTUAL_KEYS)
		names.split(' ').forEach((name, offset) => {
			if (name !== '.') expected[name] = first + offset;
		});
	assert.deepEqual({ ...C.VK }, expected);
});

test('the default scan-code table is the set 1 type 4 assignment', () => {
	const expected = words(SCANCODES).map((word) => Number(`0x${word}`));
	assert.equal(expected.length, 0x80);
	assert.deepEqual([...C.DEFAULT_SCANCODES], expected);
});

test('the E0 and E1 tables hold the prefixed keys', () => {
	const expected = words(E0_KEYS).map((pair) => pair.split(':').map((word) => Number(`0x${word}`)));
	assert.deepEqual([...C.DEFAULT_E0], expected);
	assert.deepEqual([...C.DEFAULT_E1], [[0x1d, 0x13]]);
});

test('the kbd.h modifier, attribute and cell values', () => {
	assert.deepEqual({ ...C.MOD_BITS }, { shift: 1, ctrl: 2, alt: 4, kana: 8, roya: 16, loya: 32 });
	assert.deepEqual(
		{ ...C.MOD_VK },
		{ shift: 0x10, ctrl: 0x11, alt: 0x12, kana: 0x15, roya: 0x96, loya: 0x95 }
	);
	assert.equal(C.SHFT_INVALID, 15);
	assert.deepEqual({ ...C.ATTRIBUTES }, { caplok: 1, sgcaps: 2, caplokaltgr: 4, kanalok: 8 });
	assert.deepEqual({ ...C.WCH }, { NONE: 0xf000, DEAD: 0xf001, LGTR: 0xf002 });
	assert.equal(C.DKF_DEAD, 1);
	assert.equal(C.VK_FOLLOW_ROW, 0xff);
});

test('the locale, scan-code flag and keyboard type values', () => {
	assert.deepEqual({ ...C.LOCALE_FLAGS }, { altgr: 1, shiftlock: 2, lrm_rlm: 4 });
	assert.equal(C.KBD_VERSION, 1);
	assert.deepEqual(
		{ ...C.SC_FLAGS },
		{ EXT: 0x100, MULTIVK: 0x200, SPECIAL: 0x400, NUMPAD: 0x800 }
	);
	assert.equal(C.KEYBOARD_TYPE, 4);
	assert.deepEqual(
		{ ...C.KEYBOARD_TYPES },
		{ generic: { type: 4, subtype: 0 }, jis: { type: 7, subtype: 2 } }
	);
	assert.equal(C.DISPLAY_NAME_RESOURCE, 1000);
});

test('the JIS keys and their input-method scan codes', () => {
	// Katakana/Hiragana, Henkan, Muhenkan and Yen.
	assert.deepEqual({ ...C.JIS_VKS }, { 0x70: 0xf2, 0x79: 0x1c, 0x7b: 0x1d, 0x7d: 0xe1 });
	assert.deepEqual([...C.JIS_IME_SCANCODES], [0x70, 0x79, 0x7b]);
});

test('the control and keypad keys type the characters Windows declares', () => {
	const same = (vk, unit) => ({ vk, cells: { base: unit, shift: unit } });
	const control = (vk, unit, ctrl) => ({ vk, cells: { base: unit, shift: unit, ctrl } });
	assert.deepEqual(
		[...C.SYSTEM_KEYS],
		[
			same('TAB', 9),
			same('ADD', 43),
			same('DIVIDE', 47),
			same('MULTIPLY', 42),
			same('SUBTRACT', 45),
			control('BACK', 8, 127),
			control('CANCEL', 3, 3),
			control('ESCAPE', 27, 27),
			control('RETURN', 13, 10),
			control('SPACE', 32, 32)
		]
	);
	assert.deepEqual(
		[...C.NUMPAD_KEYS],
		[...'0123456789'].map((digit) => ({ vk: `NUMPAD${digit}`, char: digit.codePointAt(0) }))
	);
});

test('the shared tables cannot be modified', () => {
	const tables = [
		'VK',
		'MOD_BITS',
		'MOD_VK',
		'ATTRIBUTES',
		'WCH',
		'LOCALE_FLAGS',
		'SC_FLAGS',
		'KEYBOARD_TYPES',
		'JIS_VKS',
		'JIS_IME_SCANCODES',
		'DEFAULT_SCANCODES',
		'DEFAULT_E0',
		'DEFAULT_E1',
		'SYSTEM_KEYS',
		'NUMPAD_KEYS'
	];
	for (const name of tables) assert.ok(Object.isFrozen(C[name]), name);
	assert.ok(Object.isFrozen(C.KEYBOARD_TYPES.generic), 'KEYBOARD_TYPES.generic');
	assert.ok(Object.isFrozen(C.KEYBOARD_TYPES.jis), 'KEYBOARD_TYPES.jis');
});
