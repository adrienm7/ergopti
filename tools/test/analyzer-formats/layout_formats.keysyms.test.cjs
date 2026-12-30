// tools/test/analyzer-formats/layout_formats.keysyms.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Formats XKB Keysyms
 * DESCRIPTION:
 * What each XKB keysym name, Unicode keysym and dead_ accent read from a
 * symbols file types, and what the reader reports instead of guessing.
 *
 * FEATURES & RATIONALE:
 * 1. The code points are the ones of X11's keysymdef.h.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');

// « name:code point » of every named keysym, as keysymdef.h defines it.
const NAMES =
	'nobreakspace:a0 exclamdown:a1 cent:a2 sterling:a3 currency:a4 yen:a5 brokenbar:a6 section:a7 ' +
	'diaeresis:a8 copyright:a9 ordfeminine:aa guillemotleft:ab notsign:ac hyphen:ad registered:ae ' +
	'macron:af degree:b0 plusminus:b1 twosuperior:b2 threesuperior:b3 acute:b4 mu:b5 paragraph:b6 ' +
	'periodcentered:b7 cedilla:b8 onesuperior:b9 masculine:ba guillemotright:bb onequarter:bc ' +
	'onehalf:bd threequarters:be questiondown:bf Agrave:c0 Aacute:c1 Acircumflex:c2 Atilde:c3 ' +
	'Adiaeresis:c4 Aring:c5 AE:c6 Ccedilla:c7 Egrave:c8 Eacute:c9 Ecircumflex:ca Ediaeresis:cb ' +
	'Igrave:cc Iacute:cd Icircumflex:ce Idiaeresis:cf ETH:d0 Ntilde:d1 Ograve:d2 Oacute:d3 ' +
	'Ocircumflex:d4 Otilde:d5 Odiaeresis:d6 multiply:d7 Oslash:d8 Ugrave:d9 Uacute:da ' +
	'Ucircumflex:db Udiaeresis:dc Yacute:dd THORN:de ssharp:df agrave:e0 aacute:e1 acircumflex:e2 ' +
	'atilde:e3 adiaeresis:e4 aring:e5 ae:e6 ccedilla:e7 egrave:e8 eacute:e9 ecircumflex:ea ' +
	'ediaeresis:eb igrave:ec iacute:ed icircumflex:ee idiaeresis:ef eth:f0 ntilde:f1 ograve:f2 ' +
	'oacute:f3 ocircumflex:f4 otilde:f5 odiaeresis:f6 division:f7 oslash:f8 ugrave:f9 uacute:fa ' +
	'ucircumflex:fb udiaeresis:fc yacute:fd thorn:fe ydiaeresis:ff space:20 exclam:21 ' +
	'quotedbl:22 numbersign:23 dollar:24 percent:25 ampersand:26 apostrophe:27 parenleft:28 ' +
	'parenright:29 asterisk:2a plus:2b comma:2c minus:2d period:2e slash:2f colon:3a ' +
	'semicolon:3b less:3c equal:3d greater:3e question:3f at:40 bracketleft:5b backslash:5c ' +
	'bracketright:5d asciicircum:5e underscore:5f grave:60 braceleft:7b bar:7c braceright:7d ' +
	'asciitilde:7e Ooblique:d8 ooblique:f8 oe:153 OE:152 EuroSign:20ac ellipsis:2026 emdash:2014 ' +
	'endash:2013 leftsinglequotemark:2018 rightsinglequotemark:2019 leftdoublequotemark:201c ' +
	'rightdoublequotemark:201d singlelowquotemark:201a doublelowquotemark:201e dagger:2020 ' +
	'doubledagger:2021 trademark:2122 permille:2030 enfilledcircbullet:2022 leftarrow:2190 ' +
	'uparrow:2191 rightarrow:2192 downarrow:2193 notequal:2260 lessthanequal:2264 ' +
	'greaterthanequal:2265 infinity:221e Greek_alpha:3b1 Greek_beta:3b2 Greek_pi:3c0 Greek_mu:3bc';

/** A symbols file of one block, its keys given as « CODE » → keysym list. */
const symbols = (keys, block = 'basic', extra = '') =>
	`xkb_symbols "${block}" {\n${extra}${Object.entries(keys)
		.map(([key, list]) => ` key <${key}> { [ ${list} ] };`)
		.join('\n')}\n};\n`;

module.exports = async () => {
	const F = load('layout_formats.js', 'LAYOUT_FORMATS');
	const read = (keys, block, extra) => F.fromXkb(symbols(keys, block, extra));
	const base = (sym) => read({ AC01: sym }).layout.rows.KeyA[0];

	// ====================================
	// ======= 1/ Named keysyms ===========
	// ====================================

	for (const word of NAMES.split(' ')) {
		const [name, point] = word.split(':');
		assert.equal(base(name), String.fromCodePoint(parseInt(point, 16)), `keysym ${name}`);
	}

	// ====================================
	// ======= 2/ Other keysym forms ======
	// ====================================

	// Unicode keysyms of 4 to 6 hex digits, up to the last code point.
	assert.equal(base('U0041'), 'A');
	assert.equal(base('U1F600'), '\u{1f600}');
	assert.equal(base('U10FFFF'), '\u{10ffff}');
	for (const sym of ['U110000', 'U041', 'U0000041', 'U00413g', 'xU0041', 'U0041x']) {
		const result = read({ AC01: sym });
		assert.deepStrictEqual(result.unmapped, [{ what: 'keysym', detail: `AC01:${sym}` }], sym);
		assert.deepStrictEqual(result.layout.rows, {}, sym);
	}
	// Letter and accent name, composed; a single character, a digit.
	assert.equal(base('scircumflex'), 'ŝ');
	assert.equal(base('Ubreve'), 'Ŭ');
	assert.equal(base('Iabovedot'), 'İ');
	assert.equal(base('q'), 'q');
	assert.equal(base('é'), 'é');
	assert.equal(base('7'), '7');
	// Not one composed character, or no accent: reported.
	for (const sym of ['qcircumflex', 'ascircumflex', 'scircumflexx', 'Ubrevex2', 'xyz', 'sfoo'])
		assert.deepStrictEqual(read({ AC01: sym }).unmapped, [
			{ what: 'keysym', detail: `AC01:${sym}` }
		]);

	// ====================================
	// ======= 3/ Levels and dead keys ====
	// ====================================

	const four = read({ AC01: ' a ,  A,b,B, ignored' });
	assert.deepStrictEqual(four.layout.rows.KeyA, ['a', 'A', 'b', 'B']);
	assert.deepStrictEqual(four.unmapped, []);
	// Empty, NoSymbol and VoidSymbol leave the level empty, silently.
	const holes = read({ AC01: ', NoSymbol, VoidSymbol, x' });
	assert.deepStrictEqual(holes.layout.rows.KeyA, [null, null, null, 'x']);
	assert.deepStrictEqual(holes.unmapped, []);

	const dead = read({ AC01: 'a, dead_circumflex', AC02: 'e, 1' });
	assert.deepStrictEqual(dead.layout.rows.KeyA, ['a', { dead: 'circumflex' }, null, null]);
	assert.deepStrictEqual(dead.layout.dead, {
		circumflex: { a: 'â', e: 'ê', 1: '¹', ' ': '^' }
	});
};
