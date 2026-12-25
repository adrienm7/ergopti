// packages/analysis/analyzer/tests/common/unit/measure/context_cut_pairs.test.cjs

/**
 * ==============================================================================
 * MODULE: Context Keys On Tables Cut To Their Most Frequent N-Grams
 * DESCRIPTION:
 * A corpus table may keep a triple and not the pair inside it. A repeat or magic
 * key still types that triple, with its whole count.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('measure: context_cut_pairs');
const { engine } = loadAnalysis();
const key = (char) => [char, null, null, null];

check('a triple whose pair the table lacks is still a run of one hand', () => {
	const layout = {
		id: 'cut',
		rows: { KeyF: key('a'), KeyD: key('t'), KeyK: key('n'), KeyJ: key(null) },
		context: { KeyJ: key({ repeat: 1 }) }
	};
	// « ttt » without « tt »: three presses of the left hand all the same.
	const { metrics } = engine.measure(layout, {
		chars: { n: 2 },
		bigrams: { aa: 1, nn: 1 },
		trigrams: { ttt: 1 }
	});
	assert.equal(metrics.hand_run, 100);
});

check('triples that a missing pair would split between two keys are still counted', () => {
	const layout = {
		id: 'cut',
		rows: { KeyF: key('a'), KeyK: key('n'), KeyJ: key(null) },
		context: { KeyJ: key({ repeat: 1 }) }
	};
	// « aa » follows « a » in one triple and « n » in the other: its first « a »
	// repeats what is before it in the first alone. « aaa » is a run of one hand.
	const { metrics } = engine.measure(layout, {
		chars: { n: 2 },
		bigrams: { nn: 1, na: 1 },
		trigrams: { aaa: 2, naa: 3 }
	});
	assert.equal(metrics.hand_run, 100);
});
