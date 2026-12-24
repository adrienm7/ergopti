// tools/test/test-editor-mutation-reference.cjs

/**
 * ==============================================================================
 * MODULE: Layout Composer Reference Layouts Behaviour Tests
 * DESCRIPTION:
 * Writes the US QWERTY and Windows French AZERTY keyboards out row by row, as
 * printed on the keys, and checks that LAYOUT_COMPOSER_REFERENCE types exactly
 * those characters and composes exactly those accented letters.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { loadEditorPackage } = require('./lib/layout-editor-package.cjs');

loadEditorPackage();
const REFERENCE = vm.runInThisContext('LAYOUT_COMPOSER_REFERENCE');

// ===============================
// ======= 1/ Physical rows ======
// ===============================

const letters = (text) => [...text].map((letter) => `Key${letter}`);
const NUMBER_ROW = [
	'Backquote',
	...[...'1234567890'].map((digit) => `Digit${digit}`),
	'Minus',
	'Equal'
];
const TOP_ROW = [...letters('QWERTYUIOP'), 'BracketLeft', 'BracketRight'];
const HOME_ROW = [...letters('ASDFGHJKL'), 'Semicolon', 'Quote', 'Backslash'];
const BOTTOM_ROW = ['IntlBackslash', ...letters('ZXCVBNM'), 'Comma', 'Period', 'Slash'];

/** Rows from the characters printed on each key; `·` is nothing on that level. */
function rows(codes, base, shift, altgr = '', altgrDead = {}) {
	const at = (text, i) => {
		const character = [...text][i];
		return character === undefined || character === '·' ? null : character;
	};
	return codes.map((code, i) => [
		code,
		[at(base, i), at(shift, i), altgrDead[code] || at(altgr, i), null]
	]);
}

const dead = (name) => ({ dead: name });

// ==========================
// ======= 2/ QWERTY ========
// ==========================

assert.equal(REFERENCE.qwerty.name, 'QWERTY (US)');
assert.deepEqual(REFERENCE.qwerty.dead, {}, 'US QWERTY has no dead key');
assert.deepEqual(
	REFERENCE.qwerty.rows,
	Object.fromEntries([
		['Space', [' ', ' ', null, null]],
		...rows(NUMBER_ROW, '`1234567890-=', '~!@#$%^&*()_+'),
		...rows(TOP_ROW, 'qwertyuiop[]', 'QWERTYUIOP{}'),
		...rows(HOME_ROW, "asdfghjkl;'\\", 'ASDFGHJKL:"|'),
		...rows(BOTTOM_ROW, '\\zxcvbnm,./', '|ZXCVBNM<>?')
	])
);

// ==========================
// ======= 3/ AZERTY ========
// ==========================

const azerty = Object.fromEntries([
	['Space', [' ', ' ', null, null]],
	...rows(NUMBER_ROW, '²&é"\'(-è_çà)=', '·1234567890°+', '··~#{[|`\\^@]}', {
		Digit2: dead('tilde'),
		Digit7: dead('grave')
	}),
	...rows(TOP_ROW, 'azertyuiop·$', 'AZERTYUIOP·£', '··€········¤'),
	...rows(HOME_ROW, 'qsdfghjklmù*', 'QSDFGHJKLM%µ'),
	...rows(BOTTOM_ROW, '<wxcvbn,;:!', '>WXCVBN?./§')
]);
azerty.BracketLeft = [dead('circumflex'), dead('diaeresis'), null, null];
assert.equal(REFERENCE.azerty.name, 'AZERTY (FR)');
assert.deepEqual(REFERENCE.azerty.rows, azerty);

// ==============================
// ======= 4/ Dead keys =========
// ==============================

/** The letters each mark composes with, from the precomposed Unicode characters. */
function composed(mark, lettersTaken, alone) {
	const table = {};
	for (const letter of lettersTaken) table[letter] = (letter + mark).normalize('NFC');
	table[' '] = alone;
	return { terminator: alone, compose: table };
}

assert.deepEqual(REFERENCE.azerty.dead, {
	circumflex: composed('\u0302', 'aeiouAEIOU', '^'),
	diaeresis: composed('\u0308', 'aeiouyAEIOU', '¨'),
	tilde: composed('\u0303', 'anoANO', '~'),
	grave: composed('\u0300', 'aeiouAEIOU', '`')
});

console.log('[OK] editor mutation: reference layouts');
