// tools/test/analyzer-comparer/analysis-edges.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Analysis at Its Edges
 * DESCRIPTION:
 * What a comparison does with what it does not expect: a failure that is not the
 * mark's refusal, a saved choice no list offers any more, and the trace of one
 * layout alone.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, read } = require('../lib/comparer-mount.cjs');
const { boxOf, nameOf } = require('./state-helpers.cjs');

/** A failure of the engine surfaces as such, and the last results stay. */
async function unexpectedFailure() {
	const page = await mount({ saved: { selected: ['qwerty', 'bepo'] } });
	const E = read('LAYOUT_ANALYSIS');
	const analyse = E.analyse;
	const broken = new Error('broken engine');
	E.analyse = () => {
		throw broken;
	};
	const surfaced = [];
	const catchIt = (error) => surfaced.push(error);
	process.on('unhandledRejection', catchIt);
	try {
		boxOf(page, nameOf('bepo')).click();
		for (let turn = 0; turn < 20 && surfaced.length === 0; turn++)
			await new Promise((resolve) => setImmediate(resolve));
	} finally {
		process.off('unhandledRejection', catchIt);
		E.analyse = analyse;
	}
	assert.deepEqual(surfaced, [broken]);
	// The page never stops being busy now: the tab is shown by its click alone.
	page.$(`la-group-${page.$('view_table').getAttribute('data-tab')}`).click();
	page.$('la-tab-table').click();
	assert.equal(page.all('#la-table tbody tr').length, 2);
}

/** A level saved that the layout no longer has gives way to its first. */
async function goneLevel() {
	const page = await mount({ saved: { heatLevel: 'gone' } });
	await page.openView('load');
	const level = page.$('la-heat-level');
	assert.equal(level.value, level.options[0].value);
}

/** A value a list no longer offers (the other axis now holds it) gives way to its first. */
async function takenChoice() {
	const page = await mount({ saved: { tab: 'pareto' } });
	const x = page.$('la-pareto-x');
	const y = page.$('la-pareto-y');
	const taken = y.value;
	await page.choose(x, taken);
	assert.equal(x.value, taken);
	assert.equal(y.value, y.options[0].value);
	assert.notEqual(y.value, taken);
}

/** One layout traced alone has no difference to show. */
async function oneTrace() {
	const page = await mount({ saved: { tab: 'trace', selected: ['qwerty'] } });
	const heads = page
		.$('la-trace-events')
		.querySelectorAll('tr')[0]
		.children.map((th) => th.textContent);
	assert.equal(heads.length, 2, heads.join(' | '));
}

(async () => {
	await mount({ saved: { corpus: 'custom', selected: ['qwerty'] } });
	await takenChoice();
	await goneLevel();
	await oneTrace();
	await unexpectedFailure();
	console.log('analysis-edges: ok');
})().catch((error) => {
	console.error(error);
	process.exit(1);
});
