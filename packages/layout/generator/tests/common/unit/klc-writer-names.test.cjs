// packages/layout/generator/tests/common/unit/klc-writer-names.test.cjs

/**
 * ==============================================================================
 * MODULE: Windows Keyboard Layout Key Name Tests
 * DESCRIPTION:
 * Checks the key names windows-keyboard-layout.cjs writes from the physical key
 * registry, in the C tables and in the KLC sections:
 * 1. which keys have a name (kind, ahk_send) and in which table (plain or E0);
 * 2. how a W3C code becomes a name, and the codes that cannot;
 * 3. the order by scan code, and the quotes of a KLC name of several words.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { MINIMAL, cTable, klcSection, named, sources } = require('./lib/klc-writer-fixtures.cjs');

/** The rows of both C name tables for a registry's `keys`. */
function cNames(keys) {
	const text = sources(MINIMAL, { context: { physicalKeys: { keys } } }).files.get('kbdtest.c');
	return {
		plain: cTable(text, 'KeyNames').rows,
		extended: cTable(text, 'KeyNamesExtended').rows
	};
}

const END = '{ 0, NULL }';

test('the words of a code are split before a capital or a digit', () => {
	const names = {
		Escape: 'Escape',
		CapsLock: 'Caps Lock',
		AudioVolumeUp: 'Audio Volume Up',
		Numpad0: 'Numpad 0',
		F1: 'F1',
		F12: 'F12',
		Lang10: 'Lang 10'
	};
	for (const [code, name] of Object.entries(names))
		assert.deepEqual(cNames({ [code]: named('SC001') }).plain, [`{ 0x01, L"${name}" },`, END]);
});

test('only a key with an ahk_send has a name', () => {
	const names = cNames({
		// A character key: Windows names it after the character it types.
		KeyA: { kind: 'key', ahk: 'SC01E', ahk_send: null },
		KeyB: { kind: 'key', ahk: 'SC030' },
		// A mouse button and the wheel have no scan code, and need none.
		MouseLeft: { kind: 'mouse_button', ahk: 'LButton', ahk_send: 'LButton' },
		WheelUp: { kind: 'wheel', ahk: 'WheelUp', ahk_send: 'WheelUp' },
		Tab: { kind: 'key', ahk: 'SC00F', ahk_send: 'Tab' }
	});
	assert.deepEqual(names, { plain: ['{ 0x0F, L"Tab" },', END], extended: [END] });
});

test('a scan code from 100 on is an E0 key, listed by its low byte', () => {
	assert.deepEqual(
		cNames({ Last: named('SC0FF'), First: named('SC100'), MetaLeft: named('SC15B') }),
		{
			plain: ['{ 0xFF, L"Last" },', END],
			extended: ['{ 0x00, L"First" },', '{ 0x5B, L"Meta Left" },', END]
		}
	);
});

test('both tables are in scan-code order, from an object or a list of pairs', () => {
	const keys = {
		Tab: named('SC00F'),
		Delete: named('SC153'),
		F1: named('SC03B'),
		ArrowUp: named('SC148'),
		Escape: named('SC001'),
		NumpadEnter: named('SC11C'),
		Backspace: named('SC00E')
	};
	const expected = {
		plain: [
			'{ 0x01, L"Escape" },',
			'{ 0x0E, L"Backspace" },',
			'{ 0x0F, L"Tab" },',
			'{ 0x3B, L"F1" },',
			END
		],
		extended: ['{ 0x1C, L"Numpad Enter" },', '{ 0x48, L"Arrow Up" },', '{ 0x53, L"Delete" },', END]
	};
	assert.deepEqual(cNames(keys), expected);
	assert.deepEqual(cNames(Object.entries(keys)), expected);
	assert.deepEqual(cNames([]), { plain: [END], extended: [END] });
});

test('a named key needs a scan code of three upper-case hex digits', () => {
	for (const ahk of ['LButton', 'SC01', 'SC0011', 'XSC001', 'SC00G', 'sc001', 'SC00f', undefined])
		assert.throws(() => cNames({ Escape: named(ahk) }), {
			message: `physical key Escape has no scan code (ahk '${ahk}')`
		});
	assert.deepEqual(cNames({ Escape: named('SC00F') }).plain[0], '{ 0x0F, L"Escape" },');
});

test('a key name is ASCII letters, digits and spaces', () => {
	// A quote or a backslash would end or escape the C string.
	for (const code of ['\u00c9scape', 'Escap\u00e9', 'Esc"ape', 'Esc\\ape', 'Esc-ape', ''])
		assert.throws(() => cNames({ [code]: named('SC001') }), {
			message: `physical key ${code} gives a non-ASCII key name`
		});
	assert.deepEqual(cNames({ 'Esc ape': named('SC001') }).plain[0], '{ 0x01, L"Esc ape" },');
});

test('the KLC lists the same names, a name of several words in quotes', () => {
	const physicalKeys = {
		keys: {
			CapsLock: named('SC03A'),
			Tab: named('SC00F'),
			NumpadEnter: named('SC11C'),
			Delete: named('SC153'),
			ArrowUp: named('SC148')
		}
	};
	const { klc } = sources(MINIMAL, { context: { physicalKeys } });
	// Lower-case scan codes, as MSKLC writes them. An unquoted name would end at
	// its first space.
	assert.deepEqual(klcSection(klc, 'KEYNAME'), ['0f\tTab', '3a\t"Caps Lock"']);
	assert.deepEqual(klcSection(klc, 'KEYNAME_EXT'), [
		'1c\t"Numpad Enter"',
		'48\t"Arrow Up"',
		'53\tDelete'
	]);
});
