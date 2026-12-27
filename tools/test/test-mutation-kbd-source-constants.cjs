// tools/test/test-mutation-kbd-source-constants.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Layout DLL Constants Behavior Test
 * DESCRIPTION:
 * Restates the numbers of kbd-dll/constants.cjs as Microsoft's references list
 * them (virtual-key runs, the kbd.h bits, scan-code tables), so that no number
 * of a layout DLL changes without this check noticing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const H = require('./lib/mutation-kbd-source-support.cjs');
const { C } = H;
const t = H.suite('keyboard layout DLL constants');

// Each run is a first code (hexadecimal) and the names that follow it.
const VK_RUNS = `
	03 CANCEL
	08 BACK TAB
	0C CLEAR RETURN
	10 SHIFT CONTROL MENU PAUSE CAPITAL KANA IME_ON JUNJA FINAL KANJI IME_OFF ESCAPE CONVERT
	1D NONCONVERT ACCEPT MODECHANGE SPACE PRIOR NEXT END HOME LEFT UP RIGHT DOWN SELECT PRINT
	2B EXECUTE SNAPSHOT INSERT DELETE HELP
	5B LWIN RWIN APPS
	5F SLEEP
	6A MULTIPLY ADD SEPARATOR SUBTRACT DECIMAL DIVIDE
	90 NUMLOCK SCROLL OEM_NEC_EQUAL OEM_FJ_MASSHOU OEM_FJ_TOUROKU OEM_FJ_LOYA OEM_FJ_ROYA
	A0 LSHIFT RSHIFT LCONTROL RCONTROL LMENU RMENU BROWSER_BACK BROWSER_FORWARD BROWSER_REFRESH
	A9 BROWSER_STOP BROWSER_SEARCH BROWSER_FAVORITES BROWSER_HOME VOLUME_MUTE VOLUME_DOWN
	AF VOLUME_UP MEDIA_NEXT_TRACK MEDIA_PREV_TRACK MEDIA_STOP MEDIA_PLAY_PAUSE LAUNCH_MAIL
	B5 LAUNCH_MEDIA_SELECT LAUNCH_APP1 LAUNCH_APP2
	BA OEM_1 OEM_PLUS OEM_COMMA OEM_MINUS OEM_PERIOD OEM_2 OEM_3 ABNT_C1 ABNT_C2
	DB OEM_4 OEM_5 OEM_6 OEM_7 OEM_8
	E1 OEM_AX OEM_102 ICO_HELP ICO_00 PROCESSKEY ICO_CLEAR PACKET
	E9 OEM_RESET OEM_JUMP OEM_PA1 OEM_PA2 OEM_PA3 OEM_WSCTRL OEM_CUSEL OEM_ATTN OEM_FINISH
	F2 OEM_COPY OEM_AUTO OEM_ENLW OEM_BACKTAB ATTN CRSEL EXSEL EREOF PLAY ZOOM NONAME PA1 OEM_CLEAR
`;

/** The expected name -> code map: the listed runs, then the four numbered families. */
function expectedVirtualKeys() {
	const expected = {};
	for (const line of VK_RUNS.trim().split('\n')) {
		const [first, ...names] = line.trim().split(' ');
		names.forEach((name, i) => (expected[name] = parseInt(first, 16) + i));
	}
	for (let n = 0; n < 10; n++) {
		expected[n] = 0x30 + n;
		expected[`NUMPAD${n}`] = 0x60 + n;
	}
	for (let n = 0; n < 26; n++) expected[String.fromCharCode(65 + n)] = 0x41 + n;
	for (let n = 1; n <= 24; n++) expected[`F${n}`] = 0x6f + n;
	return expected;
}

t.check('the virtual keys have their Windows codes', () => {
	assert.deepEqual({ ...C.VK }, expectedVirtualKeys());
});

// name=value pairs in hexadecimal, one constant group a line.
const KBD_H = `
	MOD_BITS shift=1 ctrl=2 alt=4 kana=8 roya=10 loya=20
	MOD_VK shift=10 ctrl=11 alt=12 kana=15 roya=96 loya=95
	ATTRIBUTES caplok=1 sgcaps=2 caplokaltgr=4 kanalok=8
	WCH NONE=f000 DEAD=f001 LGTR=f002
	LOCALE_FLAGS altgr=1 shiftlock=2 lrm_rlm=4
	SC_FLAGS EXT=100 MULTIVK=200 SPECIAL=400 NUMPAD=800
	JIS_VKS 112=f2 121=1c 123=1d 125=e1
`;
const SINGLES = { VK_FOLLOW_ROW: 255, SHFT_INVALID: 15, DKF_DEAD: 1, KBD_VERSION: 1 };

t.check('the kbd.h bits, markers, flags and JIS keys have their values', () => {
	for (const line of KBD_H.trim().split('\n')) {
		const [group, ...entries] = line.trim().split(' ');
		const expected = entries
			.map((entry) => entry.split('='))
			.map(([k, v]) => [k, Number(`0x${v}`)]);
		assert.deepEqual(Object.entries(C[group]), expected, group);
	}
	for (const [name, value] of Object.entries(SINGLES)) assert.equal(C[name], value, name);
});

t.check('the keyboard types, IME scan codes and display name resource', () => {
	const { generic, jis } = C.KEYBOARD_TYPES;
	assert.equal(Object.keys(C.KEYBOARD_TYPES).join(), 'generic,jis');
	assert.deepEqual(
		[C.KEYBOARD_TYPE, generic.type, generic.subtype, jis.type, jis.subtype],
		[4, 4, 0, 7, 2]
	);
	assert.equal(C.JIS_IME_SCANCODES.join(), '112,121,123');
	assert.equal(C.DISPLAY_NAME_RESOURCE, 1000);
});

// Set 1 scan codes 0x00 to 0x7F, sixteen a line; « - » is no key, and the
// letters after « + » are the flags: E extended, M multi, S special, N numpad.
const SCAN_ROWS = `
	- ESCAPE 1 2 3 4 5 6 7 8 9 0 OEM_MINUS OEM_PLUS BACK TAB
	Q W E R T Y U I O P OEM_4 OEM_6 RETURN LCONTROL A S
	D F G H J K L OEM_1 OEM_7 OEM_3 LSHIFT OEM_5 Z X C V
	B N M OEM_COMMA OEM_PERIOD OEM_2 RSHIFT+E MULTIPLY+M LMENU SPACE CAPITAL F1 F2 F3 F4 F5
	F6 F7 F8 F9 F10 NUMLOCK+EM SCROLL+M HOME+SN UP+SN PRIOR+SN SUBTRACT LEFT+SN CLEAR+SN RIGHT+SN ADD END+SN
	DOWN+SN NEXT+SN INSERT+SN DELETE+SN SNAPSHOT - OEM_102 F11 F12 CLEAR OEM_WSCTRL OEM_FINISH OEM_JUMP EREOF OEM_BACKTAB OEM_AUTO
	- - ZOOM HELP F13 F14 F15 F16 F17 F18 F19 F20 F21 F22 F23 OEM_PA3
	- OEM_RESET - ABNT_C1 - - F24 - - - - OEM_PA1 TAB - ABNT_C2 OEM_PA2
`;
const FLAG = { E: 'EXT', M: 'MULTIVK', S: 'SPECIAL', N: 'NUMPAD' };
const scanEntry = (word) => {
	if (word === '-') return 0xff;
	const [name, flags = ''] = word.split('+');
	return [...flags].reduce((value, letter) => value | C.SC_FLAGS[FLAG[letter]], C.VK[name]);
};

t.check('the standard scan-code table', () => {
	const words = SCAN_ROWS.trim().split(/\s+/);
	assert.equal(words.length, 128);
	assert.deepEqual([...C.DEFAULT_SCANCODES], words.map(scanEntry));
});

const E0_KEYS = `10:MEDIA_PREV_TRACK 19:MEDIA_NEXT_TRACK 1d:RCONTROL 20:VOLUME_MUTE 21:LAUNCH_APP2
	22:MEDIA_PLAY_PAUSE 24:MEDIA_STOP 2e:VOLUME_DOWN 30:VOLUME_UP 32:BROWSER_HOME 35:DIVIDE
	37:SNAPSHOT 38:RMENU 47:HOME 48:UP 49:PRIOR 4b:LEFT 4d:RIGHT 4f:END 50:DOWN 51:NEXT 52:INSERT
	53:DELETE 5b:LWIN 5c:RWIN 5d:APPS 5f:SLEEP 65:BROWSER_SEARCH 66:BROWSER_FAVORITES
	67:BROWSER_REFRESH 68:BROWSER_STOP 69:BROWSER_FORWARD 6a:BROWSER_BACK 6b:LAUNCH_APP1
	6c:LAUNCH_MAIL 6d:LAUNCH_MEDIA_SELECT 1c:RETURN 46:CANCEL`;
const pairs = (spec) =>
	spec.split(/\s+/).map((word) => {
		const [sc, name] = word.split(':');
		return [parseInt(sc, 16), C.VK[name]];
	});

t.check('the E0 and E1 tables', () => {
	assert.deepEqual(
		C.DEFAULT_E0.map((entry) => [...entry]),
		pairs(E0_KEYS)
	);
	assert.deepEqual(
		C.DEFAULT_E1.map((entry) => [...entry]),
		pairs('1d:PAUSE')
	);
});

// Virtual key, then the base, Shift and Control characters in hexadecimal.
const SYSTEM = `TAB 9 9, ADD 2b 2b, DIVIDE 2f 2f, MULTIPLY 2a 2a, SUBTRACT 2d 2d,
	BACK 8 8 7f, CANCEL 3 3 3, ESCAPE 1b 1b 1b, RETURN d d a, SPACE 20 20 20`;

t.check('the control keys type their characters', () => {
	const expected = SYSTEM.split(',').map((text) => {
		const [vk, base, shift, ctrl] = text.trim().split(' ');
		const cells = { base: parseInt(base, 16), shift: parseInt(shift, 16) };
		if (ctrl !== undefined) cells.ctrl = parseInt(ctrl, 16);
		return { vk, cells };
	});
	assert.deepEqual(
		C.SYSTEM_KEYS.map((key) => ({ ...key })),
		expected
	);
});

t.check('the keypad digits type their digit', () => {
	assert.deepEqual(
		C.NUMPAD_KEYS.map((key) => `${key.vk}=${String.fromCharCode(key.char)}`),
		'0123456789'.split('').map((d) => `NUMPAD${d}=${d}`)
	);
});

t.check('a caller cannot edit any exported table', () => {
	const tables = Object.entries(C).filter(([, value]) => typeof value === 'object');
	assert.equal(tables.length, 15);
	for (const [name, value] of tables) assert(Object.isFrozen(value), name);
	for (const [name, value] of Object.entries(C.KEYBOARD_TYPES))
		assert(Object.isFrozen(value), name);
});

t.done();
