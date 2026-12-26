// tools/test/analyzer-formats/analysis_panel.score.test.cjs

/**
 * ==============================================================================
 * MODULE: Analysis Panel Score Test
 * DESCRIPTION:
 * What the Studio's live panel shows for the edited layout: its score and rank,
 * its metrics with their standing and what the last edit changed, its typing
 * ways, finger load and the other analysers' scores.
 *
 * FEATURES & RATIONALE:
 * 1. Expected figures come from the engine called on its own, never from the
 *    panel's code.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { studio } = require('./analysis_panel.page.cjs');

const plain = (value) => JSON.parse(JSON.stringify(value));
const texts = (nodes) => [...nodes].map((node) => node.textContent);

// ======================================
// ======= 1/ A first analysis ==========
// ======================================

/** The engine's own analysis of a document, with the model's default settings. */
function analysis(page, doc, corpus = 'alpha', keyboard = 'iso') {
	const layout = page.module().layoutFromEditorDoc(doc);
	const settings = page.get('LAYOUT_ANALYSIS_SCORE_SETTINGS').analysisOptions(keyboard);
	const tables = page.E.prepareNgrams(page.context.LAYOUT_ANALYSIS_CORPORA[corpus]);
	return {
		layout,
		settings,
		result: page.E.analyse(layout, tables, {
			keyboard,
			format: page.E.defaultKeyboardFormat(),
			...settings,
			keyGroups: true
		})
	};
}

/** The settings, labelled, with their choices and first values. */
function controlsShown(view) {
	const { page, node } = view;
	const $ = (selector) => node.querySelector(selector);
	const values = (id) => [...node.querySelectorAll(`#${id} option`)].map((o) => o.value);

	assert.equal(node.localName, 'details');
	assert.equal(node.className, 'la-panel');
	assert.equal(node.id, 'la-live-panel');
	assert.equal(node.open, true, 'a first visit shows the panel unfolded');
	assert.equal($('summary.la-panel-title').textContent, 'Layout analysis');
	for (const [id, label] of [
		['corpus', 'Text'],
		['keyboard', 'Keyboard'],
		['heat', 'Key colors'],
		['rank', 'Rank among']
	]) {
		const select = $(`.la-panel-controls select#la-panel-${id}`);
		assert.ok(select, `the ${id} select is among the controls`);
		assert.equal($(`.la-panel-controls label[for="la-panel-${id}"]`).textContent, label);
	}
	assert.deepEqual(texts(node.querySelectorAll('#la-panel-keyboard option')), [
		...Object.keys(page.DATA.model.keyboards).map(
			(id) => page.strings[`layout_analysis.keyboard.${id}`]
		)
	]);
	assert.deepEqual(values('la-panel-keyboard'), Object.keys(page.DATA.model.keyboards));
	assert.deepEqual(values('la-panel-heat'), [
		'off',
		'score',
		'presses',
		...page.E.KEY_COST_METRICS
	]);
	assert.deepEqual(values('la-panel-rank'), ['library', 'selection']);
	assert.deepEqual(texts(node.querySelectorAll('#la-panel-rank option')), [
		'Every library layout',
		'The layouts checked in the comparison'
	]);
	assert.deepEqual(texts(node.querySelectorAll('#la-panel-heat option')).slice(0, 4), [
		'None',
		'Global score (points lost)',
		'Key presses',
		'Same finger twice (SFB)'
	]);
	assert.equal($('#la-panel-keyboard').value, 'iso');
	assert.equal($('#la-panel-heat').value, 'score');
	assert.equal($('#la-panel-rank').value, 'library');
	assert.equal($('#la-panel-corpus').value, 'alpha');
	assert.equal($('#la-panel-compare'), null, 'no hand-off button without a hand-off');
	assert.equal($('#la-panel-optimize'), null);
	assert.equal($('.la-panel-swaps'), null, 'no swaps without onSwap');
}

/** What the panel says, and keeps hidden, before any document. */
function emptyPanel(view) {
	const { page, node } = view;
	const $ = (selector) => node.querySelector(selector);
	const values = (id) => [...node.querySelectorAll(`#${id} option`)].map((o) => o.value);
	const headline = $('.la-panel-score');
	assert.equal(headline.getAttribute('role'), 'status', 'the score is announced');
	assert.equal($('.la-panel-incomplete').hidden, true);
	assert.equal(headline.textContent, '', 'nothing is shown before a document');
	assert.ok(
		texts(node.querySelectorAll('p.la-panel-note')).includes(
			'Scored with the weights and ideal finger load set in “Analyze”.'
		),
		'the panel says what it scores with from the start'
	);
	// Each text once, under its language; no option carries a class of its own.
	assert.deepEqual(values('la-panel-corpus'), ['alpha', 'beta']);
	assert.deepEqual(texts(node.querySelectorAll('#la-panel-corpus optgroup')).length, 1);
	for (const option of node.querySelectorAll('option'))
		assert.equal(option.getAttribute('class'), null, option.textContent);
	const unticked = node
		.querySelectorAll('p.la-panel-note')
		.find((p) => p.textContent === page.strings['layout_analysis.panel.rank.none_ticked']);
	assert.equal(unticked.hidden, true, 'no warning before an analysis');
	assert.equal($('.la-panel-tap-box').hidden, true);
}

/** The score, the rank and the notes beside them. */
function headlineShown(view) {
	const { page, node } = view;
	const $ = (selector) => node.querySelector(selector);
	const { layout, tables, result, others, results } = view;
	const headline = $('.la-panel-score');
	const rank = 1 + others.filter((other) => page.E.rankOrder(other, result) < 0).length;
	assert.equal(others.length, 3);
	const INFO = page.get('LAYOUT_ANALYSIS_INFO');
	assert.equal(
		headline.textContent,
		INFO.t('layout_analysis.panel.score', {
			score: INFO.format(result.score.mark, 1),
			rank,
			count: 4
		})
	);
	assert.equal(headline.className, 'la-panel-score');
	assert.deepEqual(plain(results), [
		{ score: result.score.mark, rank, count: 4, incomplete: false, change: null }
	]);
	assert.equal($('.la-panel-incomplete').hidden, true);
	assert.equal($('.la-panel-incomplete').textContent, '');
	const notes = node.querySelectorAll('.la-panel-column p.la-panel-note');
	assert.ok(
		texts(notes).includes('Scored with the weights and ideal finger load set in “Analyze”.')
	);
	const rankNote = notes.find((p) => p.textContent.startsWith('No layout is checked'));
	assert.equal(rankNote.hidden, true);
	assert.equal($('#la-panel-fingers-title').textContent, 'Finger load (%)');
	assert.equal($('#la-panel-ngrams-title').textContent, 'Worst n-grams');
	assert.equal(
		$('.la-panel-ngrams-box p.la-panel-note').textContent,
		page.strings['layout_analysis.ngrams.caption_editor']
	);
	assert.equal($('.la-panel-ngrams-box').getAttribute('aria-labelledby'), 'la-panel-ngrams-title');
	assert.ok($('#la-panel-ngrams.la-panel-ngrams .la-ngram'), 'the worst n-grams are listed');
	assert.ok(texts(node.querySelectorAll('h3')).includes('Other analyzers'));
}

/** The columns, the classes the stylesheet lays out and the shortcuts option. */
function skeletonShown(view) {
	const { page, node } = view;
	const $ = (selector) => node.querySelector(selector);
	// An element without a class has no class attribute.
	assert.equal(node.querySelectorAll('.undefined').length, 0);

	// The three columns a narrow panel stacks, in reading order.
	const body = $('.la-panel-body');
	const columns = body.querySelectorAll('.la-panel-column');
	assert.equal(columns.length, 3);
	assert.ok(columns[0].querySelector('.la-panel-controls'));
	assert.ok(columns[0].querySelector('.la-panel-score'));
	assert.ok(columns[0].querySelector('table.la-panel-metrics'));
	assert.ok(columns[1].querySelector('table.la-panel-fingers'));
	assert.ok(columns[1].querySelector('table.la-panel-analysers.la-panel-metrics'));
	assert.ok(columns[2].querySelector('section.la-panel-fingering'));
	assert.equal(body.children[3].className, 'la-panel-ngrams-box');
	// « Typed with the driver's shortcuts » sits right under the settings.
	const shortcuts = $('.la-panel-shortcuts');
	assert.equal(shortcuts.previousElementSibling.className, 'la-panel-controls');
	assert.ok(shortcuts.querySelector('p.la-panel-check input#la-panel-shortcuts'));
	assert.ok(shortcuts.querySelector('p.la-panel-note#la-panel-shortcuts-help'));
	assert.ok(shortcuts.querySelector('fieldset.la-panel-sections legend.la-sr-only'));
	assert.ok(shortcuts.querySelector('label.la-panel-check input[type="checkbox"]'));
	assert.equal(shortcuts.querySelector('#la-panel-shortcuts').checked, false);
}

/** One row per metric: its value, « i » and standing. */
function metricsShown(view) {
	const { page, node } = view;
	const $ = (selector) => node.querySelector(selector);
	const INFO = page.get('LAYOUT_ANALYSIS_INFO');
	const { result, others } = view;
	// The metrics: one row each, the value with its unit, an « i », its standing
	// among the library.
	const rows = node.querySelectorAll('.la-panel-metrics tr[data-metric]');
	assert.deepEqual(
		rows.map((row) => row.dataset.metric),
		[...page.module().PANEL_METRICS]
	);
	for (const row of rows) {
		const id = row.dataset.metric;
		const [head, value, pct, delta] = row.children;
		assert.equal(head.scope, 'row');
		assert.ok(head.textContent.startsWith(`${page.strings[`layout_analysis.metric.${id}`]} i`), id);
		assert.ok(head.querySelector(`button.la-info[data-info="${id}"]`));
		assert.equal(
			value.textContent,
			INFO.measure(result.metrics[id], page.E.metricDigits(id), INFO.metricUnit(id)),
			id
		);
		assert.equal(pct.className, 'la-panel-pct');
		assert.equal(delta.className, 'la-panel-delta');
		assert.equal(delta.textContent, '', 'a first analysis has nothing to compare with');
		const standing = page.E.percentiles(
			id,
			others.filter((o) => !o.incomplete).map((o) => o.metrics[id])
		)(result.metrics[id]);
		if (!standing) assert.equal(pct.textContent, '', id);
		else {
			const chip = pct.querySelector('button.la-pct');
			assert.equal(
				chip.textContent,
				INFO.percentile(page.strings[`layout_analysis.metric.${id}`], standing).textContent,
				id
			);
			assert.ok(
				chip.getAttribute('aria-label').includes(page.strings[`layout_analysis.metric.${id}`])
			);
		}
	}
}

/** Each finger's share beside its ideal load. */
function fingersShown(view) {
	const { page, node } = view;
	const $ = (selector) => node.querySelector(selector);
	const INFO = page.get('LAYOUT_ANALYSIS_INFO');
	const { result } = view;
	// The fingers: a table whose rows name the finger, its share and the ideal.
	const fingers = $('table.la-panel-fingers');
	assert.equal(fingers.getAttribute('role'), 'table');
	assert.equal(fingers.getAttribute('aria-labelledby'), 'la-panel-fingers-title');
	const shares = Object.entries(result.fingerShares);
	const fingerRows = fingers.querySelectorAll('tr.la-panel-finger');
	assert.equal(fingerRows.length, shares.length);
	const scale = Math.max(
		25,
		...Object.values(result.fingerShares),
		...Object.values(result.idealLoad)
	);
	shares.forEach(([id, share], at) => {
		const row = fingerRows[at];
		const target = result.idealLoad[id];
		const shown = INFO.measure(share, 1, '%');
		const ideal = ` (Ideal load: ${INFO.measure(target, 1, '%')})`;
		assert.equal(row.getAttribute('role'), 'row');
		assert.equal(row.title, `${shown}${ideal}`);
		const name = row.querySelector('th.la-panel-finger-name');
		assert.equal(name.textContent, page.strings[`layout_analysis.finger.${id}`]);
		assert.equal(name.scope, 'row');
		assert.equal(name.getAttribute('role'), 'rowheader');
		const track = row.querySelector('td.la-panel-track');
		assert.equal(track.getAttribute('aria-hidden'), 'true');
		assert.equal(track.querySelector('span.la-panel-bar').style.width, `${(share / scale) * 100}%`);
		assert.equal(
			track.querySelector('span.la-panel-target').style.left,
			`${(target / scale) * 100}%`
		);
		const value = row.querySelector('td.la-panel-finger-value');
		assert.equal(value.getAttribute('role'), 'cell');
		assert.equal(value.textContent, `${shown}${ideal}`);
		assert.equal(value.querySelector('span.la-sr-only').textContent, ideal);
	});
}

/** Every analyser's two scores, in a table that stays one. */
function analysersShown(view) {
	const { page, node } = view;
	const $ = (selector) => node.querySelector(selector);
	const INFO = page.get('LAYOUT_ANALYSIS_INFO');
	const { layout, tables } = view;
	// The other analysers: official and the reader's fingering, in their units.
	const analysers = $('table.la-panel-analysers');
	const head = analysers.children[0];
	assert.deepEqual(texts(head.children), ['', 'Official', 'Yours']);
	assert.equal(head.children[0].localName, 'td');
	assert.equal(head.children[1].scope, 'col');
	assert.equal(head.children[2].scope, 'col');
	// Its rows are grids in a narrow column: the roles are written so it stays a table.
	assert.equal(analysers.getAttribute('role'), 'table');
	assert.deepEqual(
		analysers.children.map((tr) => tr.getAttribute('role')),
		analysers.children.map(() => 'row')
	);
	assert.deepEqual(
		head.children.map((cell) => cell.getAttribute('role')),
		[null, 'columnheader', 'columnheader']
	);
	for (const tr of analysers.children.slice(1))
		assert.deepEqual(
			tr.children.map((cell) => cell.getAttribute('role')),
			['rowheader', 'cell', 'cell']
		);
	const SCORES = page.get('LAYOUT_ANALYSER_SCORES');
	const list = SCORES.analysers();
	assert.equal(analysers.children.length, list.length + 1);
	list.forEach((analyser, at) => {
		const [name, official, custom] = analysers.children[at + 1].children;
		assert.equal(name.scope, 'row');
		assert.ok(name.textContent.startsWith(`${analyser.name} i`), analyser.id);
		assert.ok(name.querySelector(`button[data-info="analyser.${analyser.id}"]`));
		assert.equal(
			name.querySelector('small.la-muted').textContent,
			page.strings[`layout_analysis.analysers.better.${analyser.better}`]
		);
		for (const [cell, options] of [
			[official, { keyboard: 'iso', fingering: 'official' }],
			[custom, { keyboard: 'iso', fingering: 'custom' }]
		]) {
			const score = SCORES.score(analyser.id, layout, tables, options);
			const expected =
				analyser.better !== 'none'
					? INFO.measure(score.value, analyser.digits, INFO.analyserUnit(analyser))
					: analyser.headline
							.map(
								(part) =>
									`${page.strings[`layout_analysis.analysers.part.${part}`]} ${INFO.measure(score.parts[part], 1, '%')}`
							)
							.join(' · ');
			assert.equal(cell.textContent, expected, `${analyser.id} ${options.fingering}`);
		}
	});
}

/** A first analysis of a fresh page, and what it shows before and after. */
async function firstAnalysis() {
	const page = studio();
	const panel = page.create();
	const results = [];
	panel.onResult((result) => results.push(result));
	const node = panel.node;
	const $ = (selector) => node.querySelector(selector);
	controlsShown({ page, node });
	emptyPanel({ page, node });

	const doc = page.documentOf('qwerty');
	panel.update(doc, 'a');
	assert.equal([...page.timers.values()][0].delay, 150, 'the analysis waits for a pause');
	panel.update(doc, 'a');
	assert.equal(page.timers.size, 1, 'a further edit restarts the pause');
	await page.settle();

	const { result, layout } = analysis(page, doc);
	const tables = page.E.prepareNgrams(page.context.LAYOUT_ANALYSIS_CORPORA.alpha);
	const others = page.E.libraryLayouts().map((other) =>
		page.E.analyse(other, tables, {
			keyboard: 'iso',
			...page.get('LAYOUT_ANALYSIS_SCORE_SETTINGS').analysisOptions('iso')
		})
	);
	const view = { page, node, layout, tables, result, others, results };
	headlineShown(view);
	skeletonShown(view);
	metricsShown(view);
	fingersShown(view);
	// The typing line: this layout types each character one way.
	assert.equal(page.E.typingRows(result, layout, 3).length, 0);
	assert.ok(
		texts(node.querySelectorAll('.la-panel-column p.la-panel-note')).includes(
			'One way per character for this corpus: nothing to choose.'
		)
	);
	analysersShown(view);
	// No tap-holds on this layout: the block stays hidden, its heading named.
	assert.equal($('.la-panel-tap-box').hidden, true);
	assert.equal($('#la-panel-tap-holds-title').textContent, 'Tap-holds');
	assert.equal($('#la-panel-tap-holds').textContent, '');
}

module.exports = async () => {
	await firstAnalysis();
};
