// packages/analysis/analyzer/tests/common/unit/keyboards/missing_values.test.cjs

/**
 * ==============================================================================
 * MODULE: Layouts With Missing Values
 * DESCRIPTION:
 * A layout read from a file may lack a level's id or its rows: each is refused
 * with the sentence that says what is missing, never taken as the word
 * « undefined » or « null ».
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('keyboards: missing_values');
const { engine } = loadAnalysis();
const FIFTH = 4;

/** A layout whose fifth level has this id. */
const withLevelId = (id) => ({
	id: 't',
	rows: {},
	levels: [
		{ id: 'base' },
		{ id: 'shift', shift: true },
		{ id: 'altgr', hold: ['altgr'] },
		{ id: 'shift_altgr', shift: true, hold: ['altgr'] },
		{ id, hold: ['mod4'] }
	],
	modifiers: {
		altgr: { label: 'AltGr', for_left_hand: ['AltRight'], for_right_hand: ['AltRight'] },
		mod4: { label: 'Mod4', for_left_hand: ['CapsLock'], for_right_hand: ['CapsLock'] }
	}
});

check('a level needs an id that is a text', () => {
	assert.equal(engine.layoutFromRows(withLevelId('mod4')).levels[FIFTH].id, 'mod4');
	for (const id of [undefined, null, true, ['mod4']])
		assert.throws(() => engine.layoutFromRows(withLevelId(id)), {
			message: `layout_analysis: t level ${FIFTH} has no id of its own`
		});
});

check('a layout needs its rows', () => {
	for (const rows of [null, undefined, 'KeyA'])
		assert.throws(() => engine.layoutFromRows({ id: 't', rows }), {
			message: 'layout_analysis: a layout needs an id and rows'
		});
});
