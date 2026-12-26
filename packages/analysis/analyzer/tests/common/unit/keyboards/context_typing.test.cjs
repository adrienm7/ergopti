// packages/analysis/analyzer/tests/common/unit/keyboards/context_typing.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Repeat Key Typing Test
 * DESCRIPTION:
 * A layout's repeat key used by an analysis: the plan types a character on it
 * after the same character when that costs less, and the characters keep their
 * identity (layout-analysis.md, « Ways of typing »).
 *
 * WHAT IS CHECKED:
 * 1. A repeated character costly on its own key goes to the repeat key, in the
 *    Basic and the supplementary planes.
 * 2. Renaming the characters of a text and of a layout changes no number.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('keyboards: context_typing');
const { engine: E } = loadAnalysis();

/**
 * `char` on the pinky's top key, a repeat key on the right index's home key,
 * and a two-character cell (`pair`) when given.
 */
const layoutOf = (char, pair) => ({
	id: 't',
	rows: {
		KeyQ: [char, null, null, null],
		...(pair ? { KeyD: [pair, null, null, null] } : {})
	},
	context: { KeyJ: [{ repeat: 1 }, null, null, null] }
});

const measure = (layout, text) => E.measure(layout, E.ngramsFromText(text));

check('a repeated character is typed by the repeat key', () => {
	for (const char of ['a', '\u{1F600}']) {
		const { metrics } = measure(layoutOf(char), char.repeat(2));
		// One of the two characters comes from the repeat key: a hand change.
		assert.equal(metrics.context_key_usage, 50, char);
		assert.equal(metrics.hand_change, 100, char);
		assert.equal(metrics.repeat, 0, char);
	}
});

check("a character's name never collides with a repeat key's", () => {
	// A cell typing « a0 » stays a text of its own, as one typing « a1 » does.
	const run = (digit) => {
		const { metrics, coverage } = measure(layoutOf('a', `a${digit}`), `aa a${digit} aa`);
		return { metrics, presses: coverage.presses };
	};
	assert.deepStrictEqual(run('0'), run('1'));
});
