// tools/test/analyzer-formats/analysis_panel.edits.test.cjs

/**
 * ==============================================================================
 * MODULE: Analysis Panel Edit Test
 * DESCRIPTION:
 * What the live panel says about an edit: the change of each metric and of the
 * score since the last analysis of the same layout, when a comparison is kept
 * or dropped, and what an incomplete or unreadable layout shows.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { opened } = require('./analysis_panel.page.cjs');

const MINUS = '−';
const plain = (value) => JSON.parse(JSON.stringify(value));

/** A metric's value and change cells. */
function cells(ui, id) {
	const [, value, , delta] = ui.$(`tr[data-metric="${id}"]`).children;
	return { value, delta };
}

/** Every delta cell's text. */
const deltas = (ui) =>
	ui.panel.node.querySelectorAll('.la-panel-delta').map((cell) => cell.textContent);

// =======================================
// ======= 1/ The change column ==========
// =======================================

/**
 * Each listed metric's change between two analyses: signed, with its unit,
 * marked better or worse in a sign and in words.
 */
async function changes() {
	const ui = opened();
	const { page, told, show } = ui;
	const row = (id) => cells(ui, id);
	const E = page.E;
	const real = E.analyse;
	// The engine's metrics, with the values this table asks for.
	let forced = {};
	E.analyse = (...args) => {
		const result = real(...args);
		Object.assign(result.metrics, forced);
		return result;
	};
	const INFO = page.get('LAYOUT_ANALYSIS_INFO');
	const better = page.strings['layout_analysis.details.verdict_better'];
	const worse = page.strings['layout_analysis.details.verdict_worse'];
	forced = {
		sfb: 0,
		sfs: 2,
		lsb: 1,
		scissors: 3,
		roll_in: 10,
		alternation: 10,
		distinct_chars: 90,
		distance: 5
	};
	await show(page.documentOf('qwerty'));
	forced = {
		// The smallest change shown, and one just under it.
		sfb: page.module().DELTA_EPSILON,
		sfs: 1,
		lsb: 1.0049,
		scissors: 3,
		roll_in: 12.5,
		alternation: 7,
		distinct_chars: 95,
		distance: 4
	};
	// Another cell content with the same forced values: a key really moved.
	await show(page.documentOf('colemak_dh'));
	const cases = [
		// metric, change, sign, verdict
		['sfb', 0.005, '+', false],
		['sfs', 1, MINUS, true],
		['roll_in', 2.5, '+', true],
		['alternation', 3, MINUS, false],
		['distinct_chars', 5, '+', null],
		['distance', 1, MINUS, true]
	];
	for (const [id, change, sign, good] of cases) {
		const { delta } = row(id);
		const shown = INFO.withUnit(
			`${sign}${INFO.format(change, E.metricDigits(id))}`,
			INFO.metricUnit(id)
		);
		if (good === null) {
			assert.equal(delta.textContent, shown, `${id}: a neutral metric has no verdict`);
			assert.equal(delta.className, 'la-panel-delta', id);
			assert.equal(delta.title, '', id);
			continue;
		}
		const mark = good ? '▲' : '▼';
		const words = good ? better : worse;
		assert.equal(delta.textContent, `${shown} ${mark} ${words}`, id);
		assert.equal(delta.classList.contains('la-panel-good'), good, id);
		assert.equal(delta.classList.contains('la-panel-bad'), !good, id);
		assert.equal(delta.title, words, id);
		const sign_ = delta.querySelector('span.la-panel-verdict');
		assert.equal(sign_.textContent, mark, id);
		assert.equal(sign_.getAttribute('aria-hidden'), 'true', 'the mark is not read twice');
		assert.equal(delta.querySelector('span.la-sr-only').textContent, ` ${words}`, id);
	}
	for (const id of ['lsb', 'scissors']) assert.equal(row(id).delta.textContent, '', id);
	assert.equal(told.results.length, 2);
	assert.equal(told.results[1].change, told.results[1].score - told.results[0].score);
	assert.notEqual(told.results[1].change, 0);
}

/** The comparison is kept for the same keys and dropped for anything else. */
async function comparisons() {
	const ui = opened();
	const { page, told, show, choose, $ } = ui;
	const last = () => told.results.at(-1);
	const qwerty = page.documentOf('qwerty');
	const colemak = page.documentOf('colemak_dh');
	await show(qwerty);
	const first = last().score;
	await show(colemak);
	const moved = last().change;
	assert.equal(moved, last().score - first);
	const column = deltas(ui);
	assert.ok(column.some((text) => text !== ''));

	// The same document rendered again: the panel is left as it is.
	const table = $('tr[data-metric="sfb"]');
	const count = told.results.length;
	await show(colemak);
	assert.equal(told.results.length, count);
	assert.equal($('tr[data-metric="sfb"]'), table, 'an open popover keeps its button');

	// Another key colour, or a rename, keeps the comparison it had.
	await choose('heat', 'presses');
	assert.equal(told.results.length, count + 1);
	assert.equal(last().change, moved);
	assert.deepEqual(deltas(ui), column);
	const renamed = page.documentOf('colemak_dh', 'mine', 'Renamed');
	await show(renamed);
	assert.equal(last().change, moved, 'the same keys keep their comparison');

	// Another layout (lineage): nothing to compare with; then edits of it.
	await show(colemak, 'b');
	assert.equal(last().change, null);
	assert.ok(deltas(ui).every((text) => text === ''));
	await show(qwerty, 'b');
	assert.equal(last().change, last().score - told.results.at(-2).score);

	// Another corpus, keyboard or setting: the earlier figures do not compare.
	const reset = async () => {
		await show(colemak, 'b');
		await show(qwerty, 'b');
		assert.notEqual(last().change, null);
	};
	await reset();
	await choose('corpus', 'beta');
	assert.equal(last().change, null, 'another corpus');
	await reset();
	await choose('keyboard', 'ansi');
	assert.equal(last().change, null, 'another keyboard');
	await reset();
	page.storage.setItem(
		page.get('LAYOUT_ANALYSIS_FILES').SETTINGS_KEY,
		JSON.stringify({ weights: { sfb: 9 } })
	);
	await show(qwerty, 'b');
	assert.equal(last().change, null, 'another weight');
}

/**
 * A host that sends new tables, a fingering edit: each drops the comparison and
 * draws again, though the document did not change.
 */
async function redraws() {
	const ui = opened();
	const { page, told, show } = ui;
	const doc = page.documentOf('qwerty');
	await show(page.documentOf('colemak_dh'));
	await show(doc);
	const count = told.results.length;
	assert.notEqual(told.results.at(-1).change, null);
	const fingering = page.get('LAYOUT_ANALYSIS_FINGERING');
	const snapshot = fingering.snapshot();
	fingering.restore(snapshot);
	await page.settle();
	assert.equal(told.results.length, count + 1, 'a fingering change draws again');
	assert.equal(told.results.at(-1).change, null);
}

// =====================================================
// ======= 2/ Incomplete and unreadable layouts ========
// =====================================================

async function incomplete() {
	const ui = opened({}, { onSwap() {} });
	const { page, told, show, $ } = ui;
	const broken = page.documentOf('qwerty');
	for (const layer of broken.layers) {
		delete layer.keys.KeyE;
		delete layer.keys.Space;
	}
	await show(broken);
	const note = $('.la-panel-incomplete');
	assert.equal(note.hidden, false);
	assert.equal(note.className, 'la-panel-note la-panel-incomplete');
	assert.equal(
		note.textContent,
		page.get('LAYOUT_ANALYSIS_INFO').t('layout_analysis.incomplete.details', {
			chars: `${page.strings['layout_analysis.incomplete.space']} e E`
		})
	);
	assert.equal(told.results.at(-1).incomplete, true);
	assert.equal(told.results.at(-1).rank, 4, 'after every complete layout');

	// An unreadable document: why, and nothing shown as computed.
	const panel = $('.la-panel-score');
	await show({ layout: { id: 'broken' } });
	assert.equal(page.logs.error.length, 1, 'the console keeps the detail');
	assert.equal(
		panel.textContent,
		page.get('LAYOUT_ANALYSIS_INFO').t('layout_analysis.panel.unavailable', {
			reason: page.strings['common.reason.unexpected']
		})
	);
	assert.equal(panel.className, 'la-panel-score la-panel-error');
	assert.equal(told.results.at(-1), null);
	assert.equal(told.heats.at(-1), null);
	assert.equal(told.highlights.at(-1), null);
	assert.equal(note.hidden, true);
	for (const selector of [
		'table.la-panel-metrics',
		'#la-panel-ngrams',
		'table.la-panel-fingers',
		'table.la-panel-analysers'
	])
		assert.equal($(selector).children.length, 0, selector);
	// It is said again at the next render, and a readable layout comes back.
	await show({ layout: { id: 'broken' } });
	assert.equal(page.logs.error.length, 2);
	await show(broken);
	assert.ok($('tr[data-metric="sfb"]'));
	assert.equal($('.la-panel-score').className, 'la-panel-score');
}

module.exports = async () => {
	await changes();
	await comparisons();
	await redraws();
	await incomplete();
};
