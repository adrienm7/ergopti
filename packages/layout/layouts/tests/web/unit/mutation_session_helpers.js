// packages/layout/layouts/tests/web/unit/mutation_session_helpers.js

/**
 * ==============================================================================
 * MODULE: Web Typing Session Tests
 * DESCRIPTION:
 * Types on one small layout written here, whose every keyMap differs, so each
 * decision of the browser emulation can be told from its neighbour: which
 * modifier wins a chord, what CapsLock does to the number-row ordering, when a
 * waiting dead key survives a press the OS keeps, and what each refusal says.
 * The expected answers follow the Lua twin's documented rules
 * (_shared/layouts/engine/composer/keylayout_emulation.lua) and the README.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import {
	MAC_KEYCODES,
	NEUTRAL,
	PASS,
	SHORTCUT,
	TYPE,
	createTypist,
	emulation
} from '../../../src/web/index.js';

const MAC = emulation.macCodes(MAC_KEYCODES, 'iso');

export const DIGITS = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'];

export const SYMBOLS = ['&', 'é', '"', "'", '(', '-', 'è', '_', 'ç', 'à'];

const row = (texts) => Object.fromEntries(texts.map((text, at) => [`Digit${DIGITS[at]}`, text]));

export const PASSED = { decision: PASS, text: null };

export const typed = (text) => ({ decision: TYPE, text });

export const chord = (text) => ({ decision: SHORTCUT, text });

// The modifiers of each keyMap, then its cells: "@id" is an action, the rest outputs.
const MAPS = [
	[
		[],
		{
			...row(SYMBOLS),
			Backquote: '²',
			Minus: ')',
			Equal: '=',
			KeyA: 'a',
			KeyD: '@acute',
			KeyE: '@e',
			KeyF: 'f',
			KeyH: '@hush',
			Space: ' '
		}
	],
	[['shift'], { ...row(DIGITS), Backquote: '³', Minus: '°', Equal: '+', KeyA: 'A' }],
	[['option'], { KeyA: 'æ', KeyD: '@grave' }],
	[['caps'], { ...row(DIGITS), Backquote: '³', Minus: '°', Equal: '+', KeyA: 'Ⓐ' }],
	[['shift', 'caps'], { ...row(SYMBOLS), Backquote: '²', Minus: ')', Equal: '=', KeyA: 'ⓐ' }],
	[['shift', 'option'], { KeyA: 'Æ' }],
	[['caps', 'option'], { KeyA: 'α' }],
	[['command'], { KeyA: 'q', KeyD: '@acute', KeyE: 'x', KeyF: 'cut', KeyG: '😀', Space: ' ' }],
	[['control'], { KeyA: 'c' }],
	[['option', 'command'], { KeyA: 'm' }]
];

const ACTIONS = {
	acute: [{ state: NEUTRAL, next: 'acute' }],
	grave: [{ state: NEUTRAL, next: 'grave' }],
	hush: [{ state: NEUTRAL, next: 'hush' }],
	lone: [{ state: NEUTRAL, next: 'lone' }],
	one: [{ state: NEUTRAL, next: 'one' }],
	ring: [{ state: NEUTRAL, next: 'ring' }],
	e: [
		{ state: NEUTRAL, output: 'e' },
		{ state: 'acute', output: 'é' },
		{ state: 'grave', next: 'acute' },
		{ state: 'hush', output: '\u0010' }
	]
};

/** The compiled layout, some keyMap cells replaced by position. */
export function layout(cells = {}, options = undefined) {
	const canonical = {
		schema: 1,
		name: 'Test',
		map_set: 'main',
		default_index: 0,
		selects: MAPS.map(([required], index) => ({ index, modifiers: [{ required, optional: [] }] })),
		key_map_sets: [
			{
				id: 'main',
				key_maps: MAPS.map(([, map], index) => ({
					index,
					keys: Object.entries({ ...map, ...cells[index] }).map(([code, value]) =>
						value.startsWith('@')
							? { code: MAC.get(code), action: value.slice(1) }
							: { code: MAC.get(code), output: value }
					)
				}))
			}
		],
		actions: Object.entries(ACTIONS).map(([id, whens]) => ({ id, whens })),
		terminators: [
			{ state: 'acute', output: '´' },
			{ state: 'grave', output: '`' },
			{ state: 'lone', output: '~' },
			{ state: 'one', output: '1' },
			{ state: 'ring', output: '°' },
			{ state: NEUTRAL, output: 'never typed at rest' },
			{ state: 'hush', output: '\u0010' }
		]
	};
	return emulation.compile(canonical, MAC_KEYCODES, 'iso', options);
}

export const MODEL = layout();

export const typist = (settings, model = MODEL) => createTypist(model, settings);

/** A typist whose acute dead key (KeyD) waits. */
export function waiting(settings, model) {
	const live = typist(settings, model);
	assert.deepEqual(live.press('KeyD'), typed(''));
	assert.equal(live.pending(), true);
	return live;
}
