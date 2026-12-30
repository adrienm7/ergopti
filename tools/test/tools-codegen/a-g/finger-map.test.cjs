// tools/test/tools-codegen/a-g/finger-map.test.cjs

/**
 * ==============================================================================
 * MODULE: Finger Map Generator Tests
 * DESCRIPTION:
 * Joins small finger tables to small registries: which keys count as writing a
 * character, which keycode names them on an ISO board, and what is refused.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { characterKeyFingers } = require('../../../lib/layouts/character-key-fingers.cjs');

/** A registry record, a character key of an ISO board unless told otherwise. */
const key = (fields) => ({
	kind: 'key',
	group: 'alphanumeric',
	ahk_send: null,
	geometry: { iso: { row: 1 } },
	...fields
});
const fingers = (table, keys) =>
	characterKeyFingers({ keys: table }, { keys }).map(({ code, kc, finger }) => [code, kc, finger]);

test('only the keys a layout gives a character to have a finger', () => {
	const table = [
		{ kc: 0, finger: 'r_pinky' },
		{ kc: 49, finger: 'l_thumb' },
		{ kc: 122, finger: 'r_pinky' }
	];
	assert.deepEqual(
		fingers(table, {
			KeyA: key({ hs: 0 }),
			Space: key({ hs: 49, ahk_send: 'Space' }),
			F1: key({ hs: 122, group: 'function' }),
			MouseLeft: key({ hs: 0, kind: 'mouse_button' })
		}),
		[['KeyA', 0, 'r_pinky']]
	);
});

test('the keycode is the one an ISO board reports', () => {
	const table = [
		{ kc: 10, finger: 'r_pinky' },
		{ kc: 50, finger: 'r_ring' }
	];
	assert.deepEqual(
		fingers(table, {
			Backquote: key({ hs: 50, macos_iso: { hs: 10 } }),
			IntlBackslash: key({ hs: 10, macos_iso: { hs: 50 } })
		}),
		[
			['Backquote', 10, 'r_pinky'],
			['IntlBackslash', 50, 'r_ring']
		]
	);
});

test('a key no ISO board has may lack a finger, another one may not', () => {
	assert.deepEqual(fingers([], { IntlRo: key({ hs: 94, geometry: {} }) }), []);
	assert.throws(() => fingers([], { KeyA: key({ hs: 0 }) }), /KeyA \(keycode 0\) has no finger/);
});
