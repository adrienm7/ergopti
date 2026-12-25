// tools/test/analyzer-formats/layout_formats.read_cyanophage.test.cjs

/**
 * ==============================================================================
 * MODULE: Reading a Cyanophage Layout
 * DESCRIPTION:
 * Cyanophage links and import strings, key by key.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');

const F = load('layout_formats.js', 'LAYOUT_FORMATS');

// Thirty distinct keys, then three 11th keys, then the thumb and a 35th.
const TEN = ['qwertyuiop', 'asdfghjkl;', 'zxcvbnm,./'];
const ELEVEN = `${TEN[0]}-${TEN[1]}'${TEN[2]}$`;
const at = (result, code) => result.layout.rows[code]?.[0];

module.exports = async () => {
	const full = F.fromCyanophage(`${ELEVEN}é1`);
	assert.equal(full.format, 'cyanophage');
	assert.equal(full.layout.id, 'cyanophage');
	assert.equal(full.layout.name, 'Cyanophage layout');
	assert.deepStrictEqual(
		['KeyQ', 'BracketLeft', 'KeyA', 'Quote', 'KeyZ', 'IntlBackslash', 'NonConvert'].map((code) =>
			at(full, code)
		),
		['q', '-', 'a', "'", 'z', '=', 'é']
	);
	assert.deepStrictEqual(full.layout.rows.NonConvert, ['é', 'É', null, null]);
	assert.deepStrictEqual(full.layout.rows.Slash, ['/', null, null, null]);
	assert.deepStrictEqual(full.layout.rows.Space, [' ', null, null, null]);
	assert.deepStrictEqual(full.unmapped, [{ what: 'key', detail: '35 (1)' }]);

	// Ten columns for 30; « ^ » is the Shift key, ß has no one-letter capital.
	const ten = F.fromCyanophage(` ${TEN[0]}\n ${TEN[1]} ${TEN[2].slice(0, 8)}^ß `);
	assert.equal(at(ten, 'KeyA'), 'a');
	assert.equal(at(ten, 'Period'), undefined);
	assert.deepStrictEqual(ten.layout.rows.Slash, ['ß', null, null, null]);
	assert.equal(ten.layout.rows.Quote, undefined);

	// A link's parameter is URL-encoded, « + » a space; a bare string is taken as it is.
	const link = F.fromCyanophage(
		`  https://x.test/p.html?mode=a&layout=${encodeURIComponent(ELEVEN)}+&lan=en  `
	);
	assert.equal(at(link, 'IntlBackslash'), '=');
	assert.equal(at(link, 'Semicolon'), ';');
	const bare = F.fromCyanophage(`${TEN[0]}${TEN[1]}${TEN[2].slice(0, 7)}%2+`);
	assert.deepStrictEqual(
		['Comma', 'Period', 'Slash'].map((code) => at(bare, code)),
		['%', '2', '+']
	);
	assert.throws(() => F.fromCyanophage('?layout=%E0%A4'), {
		code: 'format_invalid',
		detail: 'cyanophage layout= is not URL-encoded'
	});

	for (const length of [29, 31, 32, 36])
		assert.throws(() => F.fromCyanophage('a'.repeat(length)), {
			code: 'format_length',
			detail: `cyanophage ${length}`,
			values: { count: length, expected: '30, 33, 34, 35' }
		});

	// Duplicates name both places in the string's own columns.
	assert.throws(() => F.fromCyanophage(`${ELEVEN.slice(0, 12)}q${ELEVEN.slice(13)}`), {
		code: 'format_duplicate',
		values: { char: 'q', row1: 1, column1: 1, row2: 2, column2: 2 }
	});
	assert.throws(() => F.fromCyanophage(`${TEN[0]}${TEN[1]}q${TEN[2].slice(1)}`), {
		code: 'format_duplicate',
		values: { char: 'q', row1: 1, column1: 1, row2: 3, column2: 1 }
	});

	// A link is found whatever surrounds it.
	assert.equal(at(F.fromCyanophage(`  layout=${encodeURIComponent(ELEVEN)}`), 'KeyQ'), 'q');
};
