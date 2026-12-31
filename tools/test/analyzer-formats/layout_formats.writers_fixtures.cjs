// tools/test/analyzer-formats/layout_formats.writers_fixtures.cjs

/**
 * ==============================================================================
 * MODULE: Layout Writer Fixtures
 * DESCRIPTION:
 * Loads the formats module, the analysis engine and its data for the tests of
 * the writers and share links.
 * ==============================================================================
 */

'use strict';

const { load } = require('./load.cjs');

const DATA = load('_generated/analysis_data.js', 'LAYOUT_ANALYSIS_DATA');
const ANALYSIS = load('analysis_engine.js', 'LAYOUT_ANALYSIS', { LAYOUT_ANALYSIS_DATA: DATA });

/** The formats module, with the page globals a test may replace. */
const formats = (globals = {}) => load('layout_formats.js', 'LAYOUT_FORMATS', globals);

/** The module of the text levels, over a formats module. */
const textLevels = (LAYOUT_FORMATS) =>
	load('readers/layout_text_levels.js', 'LAYOUT_TEXT_LEVELS', { LAYOUT_FORMATS });

/** A plain copy, so that values of another realm compare. */
const plain = (value) => JSON.parse(JSON.stringify(value));

// Neo-like levels of its own and source layers, for the source tests.
const MODIFIERS = {
	mod3: { label: 'Mod3', for_right_hand: ['CapsLock'], for_left_hand: ['Backslash', 'CapsLock'] },
	mod4: { label: 'Mod4', for_right_hand: ['IntlBackslash'], for_left_hand: ['AltRight'] },
	altgr: { label: 'AltGr', for_right_hand: ['AltRight'], for_left_hand: ['AltRight'] }
};
const neo = (levels, rows) => ({ id: 'neo', levels, modifiers: MODIFIERS, rows, dead: {} });
const NEO_LEVELS = [
	{ id: 'base' },
	{ id: 'shift', shift: true },
	{ id: 'mod3', hold: ['mod3'] },
	{ id: 'shift_mod3', shift: true, hold: ['mod3'] },
	{ id: 'mod4', hold: ['mod4'] },
	{ id: 'mod3_mod4', hold: ['mod3', 'mod4'] }
];
const row = (...cells) => cells.concat(Array(6 - cells.length).fill(null));

const layer = (id, required, keys, extra = {}) => ({
	id,
	required,
	optional: [],
	keys,
	...extra
});
const held = (id, keys = []) => ({ id, mode: 'held', keys });
const A = { KeyA: { text: 'a' } };

/** A source with a level of its own, shortcuts and dead keys. */
function sourceDocument() {
	return {
		layout: { id: 'src', name: 'Source' },
		modifiers: [held('mod3', ['CapsLock', 'Backslash'])],
		layers: [
			layer('base', [], {
				KeyA: { text: 'a' },
				KeyB: { dead_key: 'acute' },
				KeyC: { magic: 'm', text: 'no' },
				KeyE: { repeat: 1, text: 'no' },
				KeyK: { action: 'undo' },
				CapsLock: { text: 'ignored' },
				AltRight: { text: 'ignored' }
			}),
			layer('sym', ['mod3'], { KeyA: { text: '' }, KeyB: { text: 'b' } }),
			layer('ctrl', ['meta', 'shift'], { KeyA: { text: 'w' } }),
			layer('shortcuts', ['meta'], {
				KeyA: { text: 'q' },
				KeyB: { text: 'z' },
				KeyK: { text: 'k' },
				KeyC: { dead_key: 'acute' }
			}),
			layer('greek', ['alt_right', 'mod3'], { KeyA: { text: 'g' } })
		],
		dead_keys: [
			{
				id: 'acute',
				terminator: '´',
				rules: [
					{ input: 'a', text: 'á' },
					{ input_dead_key: 'acute', text: '¨' },
					{ input: 'b', next: 'other' }
				]
			},
			{ id: 'other', terminator: '', rules: [] }
		]
	};
}

module.exports = {
	sourceDocument,
	DATA,
	ANALYSIS,
	formats,
	textLevels,
	plain,
	NEO_LEVELS,
	neo,
	row,
	layer,
	held,
	A
};
