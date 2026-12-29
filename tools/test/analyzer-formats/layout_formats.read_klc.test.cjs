// tools/test/analyzer-formats/layout_formats.read_klc.test.cjs

/**
 * ==============================================================================
 * MODULE: Reading a KLC's Rows and Dead Keys
 * DESCRIPTION:
 * The LAYOUT, DEADKEY and LIGATURE sections of a Windows KLC.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');

const F = load('layout_formats.js', 'LAYOUT_FORMATS');

const SCANCODES = { '1a': 'KeyQ', 10: 'KeyW', '1e': 'KeyA' };

/** A KLC of the given shift states and following sections. */
const klc = (states, sections) =>
	['KBD\tt\t"Test"', 'SHIFTSTATE', ...states, ...sections, 'ENDKBD'].join('\r\n');

module.exports = async () => {
	const result = F.fromKlc(
		klc(
			['0', '1', '2', '6', '7'],
			[
				'LAYOUT',
				// The scan code in capitals; the state 2 (Ctrl) column has no layer here.
				'1A Q 0 q 0051 0011 005e@ 00E9 zzz // comment',
				'10 W 0 w -1 -1 %% -1',
				'1e A 0 -1 -1 -1 -1 -1',
				'99 Z 0 z Z',
				'KEYNAME',
				'01 Esc',
				'LIGATURE',
				'Q 1 0061 0062',
				'DEADKEY 005E',
				'0061 00e2',
				'0065 00A8@',
				'0020',
				'KEYNAME_DEAD',
				'005e "CIRCUMFLEX"'
			]
		),
		SCANCODES
	);
	assert.deepStrictEqual(result.layout.rows, {
		KeyQ: ['q', 'Q', { dead: 'dead_005e' }, 'é'],
		KeyW: ['w', null, null, null]
	});
	assert.deepStrictEqual(result.layout.dead, {
		dead_005e: { a: 'â', e: { dead: 'dead_00a8' } }
	});
	assert.deepStrictEqual(result.unmapped, [{ what: 'ligature', detail: 'Q' }]);

	// A « %% » cell takes its LIGATURE row's characters; a lone « @ » is no dead key.
	const joined = F.fromKlc(
		klc(
			['0', '1', '2', '6'],
			[
				'LAYOUT',
				'1a Q 0 q %% %% %%',
				'1e A 0 @ 0040 -1 a@',
				'LIGATURE',
				'Q 1 00ab 00a0 // both',
				'Q 2 0061 0062',
				'Q 3 zzzz',
				'W 1 0061'
			]
		),
		SCANCODES
	);
	assert.deepStrictEqual(joined.layout.rows, {
		KeyQ: ['q', '\u00ab\u00a0', null, null],
		KeyA: ['@', '@', { dead: 'dead_0061' }, null]
	});
	// The Ctrl column has no layer, a damaged row and a row without its cell no text.
	assert.deepStrictEqual(
		joined.unmapped,
		['Q', 'Q', 'W'].map((detail) => ({ what: 'ligature', detail }))
	);

	// A DEADKEY line whose codes are not four hex digits is refused with the line.
	for (const line of ['006 00e2', '0061 00e2a', '0061 zzzz', '0061 zz@', 'a0061 00e2']) {
		assert.throws(
			() => F.fromKlc(klc(['0'], ['DEADKEY 005e', line]), SCANCODES),
			{ code: 'format_invalid', detail: `DEADKEY ${line}` },
			line
		);
	}

	// Without shift states no column means anything.
	assert.throws(() => F.fromKlc(klc([], ['LAYOUT', '10 W 0 w']), SCANCODES), {
		code: 'format_invalid',
		detail: 'SHIFTSTATE'
	});
};
