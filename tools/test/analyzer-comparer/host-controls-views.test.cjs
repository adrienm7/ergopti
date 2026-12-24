// tools/test/analyzer-comparer/host-controls-views.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's view controls
 * DESCRIPTION:
 * The choices of each view (frame, heat map, Pareto, trace, boards), the
 * visitor's metrics, the restore buttons and the blend.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { open, read, libraryEntry, tr, watch, input, tick } = require('./host-helpers.cjs');

const values = (select) => select.options.map((option) => option.value);
const rejections = [];
process.on('unhandledRejection', (error) => rejections.push(error));
/** A library layout under another id and name, the visitor's own. */
const mine = (id, name) => ({ ...libraryEntry('qwerty'), id, name, origin: 'user' });
const turn = () => new Promise((done) => setTimeout(done, 10));

/** Acts on a view and requires that it was drawn anew. */
function redraws(page) {
	const view = (id) => page.$(`view_${id}`).innerHTML;
	return async (id, act, label) => {
		const before = view(id);
		await act();
		assert.notEqual(view(id), before, `${label} redraws the view`);
	};
}

async function viewsAndChoices() {
	const page = await open();
	const seen = watch(page);
	const redrawn = redraws(page);
	const [first, second, third] = seen.results.map((r) => r.layout.id);

	await page.openView('details');
	await page.choose('la-frame-main', second);
	assert.equal(page.$('la-frame-main').value, second);
	assert.equal(page.$('la-frame-comp').value, '');
	await page.choose('la-frame-comp', third);
	assert.equal(page.$('la-frame-comp').value, third);
	// Choosing the compared layout as the principal drops the comparison.
	await redrawn('details', () => page.choose('la-frame-main', third), 'the principal');
	assert.equal(page.$('la-frame-main').value, third);
	assert.equal(page.$('la-frame-comp').value, '');
	await page.choose('la-frame-main', '');
	await page.press('la-tab-load');
	await page.press('la-tab-details');
	assert.equal(page.$('la-frame-main').value, third, 'an empty choice changes nothing');
	await page.choose('la-frame-main', first);
	await redrawn('details', () => page.choose('la-frame-comp', second), 'the comparison');
	await redrawn('details', () => page.choose('la-frame-comp', ''), 'no comparison');
	assert.equal(page.$('la-frame-comp').value, '');
	await page.choose('la-frame-comp', second);

	await redrawn('details', () => page.choose('la-heat-metric', 'score'), 'the heat metric');
	assert.equal(page.saved().heat, 'score');
	await redrawn('details', () => tick(page, 'la-heat-diff', true), 'the difference');
	assert.equal(page.saved().heatDiff, true);
	await tick(page, 'la-heat-diff', false);
	assert.equal(page.saved().heatDiff, false);
	const level = values(page.$('la-heat-level')).find((value) => value !== 'base');
	await redrawn('details', () => page.choose('la-heat-level', level), 'the level');
	assert.equal(page.saved().heatLevel, level);
}

async function chartChoices() {
	const page = await open();
	const redrawn = redraws(page);
	await page.openView('chains');
	const event = values(page.$('la-worst-event'))[1];
	await redrawn('chains', () => page.choose('la-worst-event', event), 'the event');
	await redrawn('chains', () => page.choose('la-matrix-by', 'points'), 'the matrix colour');
	assert.equal(page.saved().matrixBy, 'points');

	await page.openView('pareto');
	await redrawn('pareto', () => page.choose('la-pareto-x', 'redirect'), 'the x value');
	assert.equal(page.saved().pareto.x, 'redirect');
	await redrawn('pareto', () => page.choose('la-pareto-y', 'sfs'), 'the y value');
	assert.deepEqual(page.saved().pareto, { x: 'redirect', y: 'sfs', frontOnly: false });
	// The same value on both axes moves the other one to the first other value.
	await page.choose('la-pareto-x', 'sfs');
	assert.deepEqual(page.saved().pareto, { x: 'sfs', y: 'mark', frontOnly: false });
	await page.choose('la-pareto-x', 'mark');
	const y = page.saved().pareto.y;
	const E = read('LAYOUT_ANALYSIS');
	assert.equal(
		y,
		Object.keys(E.METRICS).find((id) => E.METRICS[id].better !== 'none')
	);
	await redrawn('pareto', () => tick(page, 'la-pareto-front', true), 'the frontier');
	assert.equal(page.saved().pareto.frontOnly, true);

	await page.openView('trace');
	await redrawn('trace', () => input(page, 'la-trace-text', 'qzxw'), 'the trace text');
	assert.equal(page.saved().traceText, 'qzxw');

	await page.openView('heatmaps');
	await redrawn('heatmaps', () => page.choose('la-heats-metric', 'score'), 'the metric');
	await redrawn('heatmaps', () => page.choose('la-heats-count', '2'), 'the board count');
	await redrawn('heatmaps', () => tick(page, 'la-heats-shared', false), 'the shared scale');
	assert.deepEqual(page.saved().heats, {
		metric: 'score',
		count: 2,
		shared: false,
		level: 'base'
	});
	const other = values(page.$('la-heats-level')).find((value) => value !== 'base');
	await redrawn('heatmaps', () => page.choose('la-heats-level', other), 'the boards’ level');
	assert.equal(page.saved().heats.level, other);

	await page.press('la-share');
	assert.equal(page.clipboard.length, 1);
	assert.ok(page.clipboard[0].includes('layouts='), page.clipboard[0]);
}

async function userMetricsAndMovement() {
	const E = read('LAYOUT_ANALYSIS');
	const metric = (id) => ({ id, name: id, window: 'bigram', query: 'same_finger' });
	const page = await open({ saved: { userMetrics: [metric('m2')] } });
	await page.openView('custom');
	const queries = () => page.all('.la-user-metric-query');
	const stored = () => page.saved().userMetrics;

	// A new metric takes the first free number and the cursor.
	await page.press('la-user-metrics-add');
	assert.deepEqual(stored()[1], { id: 'm3', name: '', window: E.WINDOW_KINDS[0], query: '' });
	assert.equal(queries().length, 2);
	assert.equal(page.document.activeElement, queries()[1]);
	while (stored().length < E.WINDOW_MAX_METRICS) await page.press('la-user-metrics-add');
	await page.press('la-user-metrics-add');
	assert.equal(stored().length, E.WINDOW_MAX_METRICS);
	assert.equal(new Set(stored().map((m) => m.id)).size, E.WINDOW_MAX_METRICS);
}

/** Presses a measure whose engine call fails, and reads what is said and raised. */
async function failing(page, name, button, status) {
	const E = read('LAYOUT_ANALYSIS');
	const real = E[name];
	const failure = new Error(`no ${name}`);
	E[name] = () => {
		throw failure;
	};
	rejections.length = 0;
	try {
		await page.press(button);
	} finally {
		E[name] = real;
	}
	assert.equal(
		page.text(status),
		tr('layout_analysis.movement.rank_failed', { reason: tr('common.reason.unexpected') })
	);
	assert.deepEqual(rejections, [failure]);
}

async function failedMeasures() {
	const E = read('LAYOUT_ANALYSIS');
	const metric = (id) => ({ id, name: id, window: 'bigram', query: 'same_finger' });
	// A measure that fails says so, and the error still reaches the page's report.
	const many = await open({ saved: { userMetrics: [metric('m1')] } });
	await many.press('la-user-metrics-all');
	// One layout per turn of the timers, which settle() does not wait for.
	while (many.$('la-user-metrics-all').disabled) await new Promise((done) => setTimeout(done, 1));
	assert.equal(
		many.text('la-user-metrics-status'),
		tr('layout_analysis.user_metrics.all_done', { count: 3 })
	);
	const min = E.PERCENTILE_MIN_REFERENCES;
	E.PERCENTILE_MIN_REFERENCES = 1;
	try {
		const page = await open({ saved: { userMetrics: [metric('m1')] } });
		await failing(page, 'windowMetrics', 'la-user-metrics-all', 'la-user-metrics-status');
		await failing(page, 'movementTable', 'la-movement-rank', 'la-movement-rank-status');
	} finally {
		E.PERCENTILE_MIN_REFERENCES = min;
	}
}

/** Each section with a restore button: what it saves and one of its fields. */
function restoreCases(page) {
	return [
		{
			restore: 'la-shortcuts-restore',
			title: 'layout_analysis.shortcuts.title',
			saved: () => page.saved().shortcuts.letters.a,
			field: () => page.$('la-shortcut-letters').querySelector('input'),
			status: 'la-shortcuts-status'
		},
		{
			restore: 'la-forms-restore',
			title: 'layout_analysis.forms.title',
			saved: () => page.saved().formWeights['40'],
			field: () => page.$('la-form-list').querySelector('input'),
			status: 'la-forms-status'
		},
		{
			restore: 'la-ideal-restore',
			title: 'layout_analysis.ideal.title',
			saved: () => page.saved().idealLoad.lp,
			field: () => page.$('la-ideal-list').querySelector('input')
		},
		{
			restore: 'la-restore',
			title: 'layout_analysis.weights.title',
			saved: () => Object.values(page.saved().weights)[0],
			field: () => page.$('la-weight-list').querySelector('input')
		}
	];
}

async function restoreSection(page, seen, section) {
	const { restore, title, saved, field, status } = section;
	const step = tr('edit_history.undo_step', {
		step: tr('edit_history.step.restore', { name: tr(title) })
	});
	const undoButton = () => page.$(restore).closest('section').querySelector('.la-undo-button');
	const standard = field().value;
	// At the defaults there is nothing to take back.
	await page.press(restore);
	assert.equal(undoButton(), null, restore);
	// The ideal load stays at 100 %: what one finger takes, the next one gives.
	const mine = String(Number(standard) + 0.5);
	field().value = mine;
	await page.fire(field(), 'input');
	if (restore === 'la-ideal-restore') {
		const next = page.$('la-ideal-list').querySelectorAll('input')[1];
		next.value = String(Number(next.value) - 0.5);
		await page.fire(next, 'input');
	}
	assert.equal(String(saved()), mine, restore);
	if (status) page.$(status).textContent = 'stale';
	let before = seen.count;
	await page.press(restore);
	assert.equal(field().value, standard, restore);
	assert.equal(String(saved()), standard, restore);
	assert.ok(seen.count > before, `${restore} compares again`);
	if (status) assert.equal(page.text(status), '', restore);
	assert.equal(page.$('la-undo').getAttribute('aria-label'), step, restore);

	before = seen.count;
	await page.press(undoButton());
	assert.equal(field().value, mine, `${restore} undone`);
	assert.equal(String(saved()), mine, `${restore} undone`);
	assert.ok(seen.count > before, `${restore} undone compares again`);
	// Back to the defaults for the next section; an earlier offer is dropped.
	await page.press(restore);
	assert.ok(undoButton(), restore);
	await page.press(restore);
	assert.equal(undoButton(), null, `${restore} has nothing left to undo`);
}

async function restores() {
	const page = await open();
	const seen = watch(page);
	for (const section of restoreCases(page)) await restoreSection(page, seen, section);
}

/** Waits for what the page does after it has settled (a link read, a store). */
async function until(page, condition, what) {
	for (let i = 0; i < 300 && !condition(); i++) await turn();
	await page.settle();
	assert.ok(condition(), what);
}

async function blends() {
	const D = read('LAYOUT_ANALYSIS_DATA');
	const [first, second] = D.corpora;
	const recipe = [
		{ id: first.id, weight: 3 },
		{ id: second.id, weight: 1 }
	];
	const page = await open({ saved: { corpus: 'blend', blend: recipe } });
	await until(page, () => page.$('la-corpus').value === 'blend', 'the blend is mixed again');
	assert.equal(page.$('la-blend-weight-0').value, '3');
	assert.equal(page.$('la-blend-corpus-1').value, second.id);
	assert.ok(!page.text('la-blend-status').includes(tr('layout_analysis.blend.lost')));

	// A blend of an own text that is gone says so, unless a link names another text.
	const lost = [{ id: 'gone', weight: 1 }];
	const saved = { corpus: 'blend', blend: lost };
	const alone = await open({ saved });
	assert.equal(alone.text('la-blend-status'), tr('layout_analysis.blend.lost'));
	const other = await open({ saved, search: '?corpus=sample' });
	assert.equal(other.text('la-blend-status'), '');
	const mixed = await open({ saved, search: `?blend=${first.id}:1` });
	await until(mixed, () => mixed.$('la-corpus').value === 'blend', 'the link’s blend');
	assert.ok(!mixed.text('la-blend-status').includes(tr('layout_analysis.blend.lost')));
	const fine = await open({ saved: { corpus: 'sample' } });
	assert.equal(fine.text('la-blend-status'), '');

	// A blend that cannot be loaded says so, and the error still reaches the report.
	delete (window.LAYOUT_ANALYSIS_CORPORA || {})[first.id];
	rejections.length = 0;
	const failed = await open({
		saved: { corpus: 'blend', blend: recipe },
		before: (p) => p.failScripts.add(first.script.split('/').pop())
	});
	await until(
		failed,
		() => failed.text('la-blend-status') === tr('layout_analysis.blend.failed'),
		'the failure is said'
	);
	assert.equal(rejections.length, 1);
}

async function main() {
	await viewsAndChoices();
	await chartChoices();
	await userMetricsAndMovement();
	await failedMeasures();
	await restores();
	await blends();
	console.log("the comparer's view controls: OK");
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
