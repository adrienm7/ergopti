// tools/test/analyzer-comparer/duel-frame.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Face to Face
 * DESCRIPTION:
 * The Principal and Comparison frame, the face to face of the two layouts and
 * the view the visitor chooses, kept for the next visit.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { read } = require('../lib/comparer-mount.cjs');
const { LEADERS, page$, t, texts, measured, openEight, run } = require('./duel-helpers.cjs');

/** The themes' values in the order the face to face lists them, each once. */
function duelIds(page) {
	const themes = page.api.tabMetrics();
	const fingers = ['lp', 'lr', 'lm', 'li', 'ri', 'rm', 'rr', 'rp'].map((f) => `finger:${f}`);
	const ids = ['score', ...LEADERS, ...fingers, ...themes.fingers];
	for (const theme of ['bigrams', 'trigrams', 'rows', 'misc']) ids.push(...themes[theme]);
	return Array.from(new Set(ids));
}

/** One row of the face to face as it must read: label, both values, the gap. */
function duelLine(id, a, b) {
	const word = (v) => {
		const mark = { better: '▲ ', worse: '▼ ', same: '= ', none: '' }[v];
		return `${mark}${t(`layout_analysis.details.verdict_${v}`)}`;
	};
	const judge = (higher, x, y) => (x === y ? 'same' : higher === x > y ? 'better' : 'worse');
	const signed = (v, digits) => `${v > 0 ? '+' : ''}${page$.I.format(v, digits)}`;
	if (id === 'score') {
		const [x, y] = [a.score.mark, b.score.mark];
		const points = (v) => page$.I.withUnit(v, t('layout_analysis.unit.points'));
		return [
			t('layout_analysis.table.score'),
			points(page$.I.format(x, 1)),
			points(page$.I.format(y, 1)),
			`${points(signed(x - y, 1))} ${word(judge(true, x, y))}`
		];
	}
	if (id.startsWith('finger:')) {
		const finger = id.slice('finger:'.length);
		const [x, y] = [a.fingerShares[finger], b.fingerShares[finger]];
		// The share closer to the ideal load is the better one.
		const [gapX, gapY] = [x, y].map((v) => Math.abs(v - a.idealLoad[finger]));
		return [
			t('layout_analysis.frame.diff_finger', {
				finger: t(`layout_analysis.finger.${finger}`)
			}),
			page$.I.measure(x, 1, '%'),
			page$.I.measure(y, 1, '%'),
			`${page$.I.withUnit(signed(x - y, 1), '%')} ${word(judge(false, gapX, gapY))}`
		];
	}
	const [x, y] = [a.metrics[id], b.metrics[id]];
	const better = page$.E.METRICS[id].better;
	return [
		t(`layout_analysis.metric.${id}`),
		measured(id, x),
		measured(id, y),
		`${page$.I.withUnit(signed(x - y, page$.E.metricDigits(id)), page$.I.metricUnit(id))} ${word(
			better === 'none' ? 'none' : judge(better === 'higher', x, y)
		)}`
	];
}

/** Checks the whole face to face of two layouts; returns its verdict texts. */
function checkDuelTable(page, main, comp) {
	const [a, b] = [page.of(main), page.of(comp)];
	const names = [a.layout.name, b.layout.name];
	assert.equal(
		page.text('la-frame-diff-label'),
		t('layout_analysis.frame.diff_title', { main: names[0], comp: names[1] })
	);
	assert.equal(page.$('la-frame-diff-none').hidden, true);
	assert.equal(page.$('la-frame-diff-wrap').hidden, false);
	const head = Array.from(page.all('#la-frame-diff-table thead th'));
	assert.deepEqual(texts(head), [
		t('layout_analysis.details.metric_column'),
		...names,
		t('layout_analysis.details.delta')
	]);
	for (const th of head) assert.equal(th.scope, 'col');
	const ids = duelIds(page);
	const rows = Array.from(page.all('#la-frame-diff-table tbody tr'));
	assert.equal(rows.length, ids.length);
	const sources = read('window.LAYOUT_ANALYSIS_DATA').sources.items;
	rows.forEach((tr, i) => {
		const [th, ...cells] = tr.children;
		const info = th.querySelector('.la-info');
		const [label, x, y, gap] = duelLine(ids[i], a, b);
		assert.equal(th.scope, 'row');
		assert.equal(th.textContent, info ? `${label} i` : label, ids[i]);
		assert.equal(info ? info.dataset.info : null, sources[ids[i]] ? ids[i] : null);
		assert.deepEqual(texts(cells), [x, y, gap], ids[i]);
		assert.equal(cells[2].className, 'la-delta');
	});
	return rows.map((tr) => tr.children[3].querySelector('small').className);
}

async function checkDuel(page) {
	await page.openView('duel');
	const verdicts = new Set(checkDuelTable(page, 'ergopti', 'bepo'));
	assert.ok(verdicts.has('la-verdict la-verdict-better'));
	assert.ok(verdicts.has('la-verdict la-verdict-worse'));
	// Two copies of one layout are level everywhere a measure is scored.
	await page.choose('la-frame-main', 'qwerty');
	await page.choose('la-frame-comp', 'u_copy');
	assert.deepEqual(
		new Set(checkDuelTable(page, 'qwerty', 'u_copy')),
		new Set(['la-verdict la-verdict-same', 'la-verdict la-verdict-none'])
	);
	// No Comparison chosen: the best other layout is taken.
	await page.choose('la-frame-main', 'ergopti');
	await page.choose('la-frame-comp', '');
	const other = page.results[1].layout.id;
	assert.equal(page.results[0].layout.id, 'ergopti');
	assert.equal(page.$('la-frame-comp').value, other);
	checkDuelTable(page, 'ergopti', other);
}

/** The two frame lists follow the results. */
function checkFrame(page) {
	const ids = page.results.map((r) => r.layout.id);
	const names = page.results.map((r) => r.layout.name);
	assert.deepEqual(page.values('la-frame-main'), ids);
	assert.deepEqual(page.labels('la-frame-main'), names);
	assert.equal(page.$('la-frame-main').value, 'ergopti');
	assert.deepEqual(page.values('la-frame-comp'), ['', ...ids.filter((id) => id !== 'ergopti')]);
	assert.equal(page.labels('la-frame-comp')[0], t('layout_analysis.details.versus_none'));
	assert.equal(page.$('la-frame-comp').value, 'bepo');
}

async function checkTabs(page) {
	await page.openView('duel');
	assert.equal(page.saved().tab, 'duel');
	await page.openView('overview');
	assert.equal(page.saved().tab, 'overview');
	// A layout opened from a figure shows its view without keeping it.
	await page.press(page.chartRows()[0]);
	assert.equal(page.$('view_details').hidden, false);
	assert.equal(page.saved().tab, 'overview');
	await page.openView('table');
	assert.equal(page.saved().tab, 'table');
	// The Optimiser leading here is the visitor's choice.
	page.comparer.useShared({ view: 'overview', corpus: 'sample', keyboard: 'iso' });
	await page.settle();
	assert.equal(page.saved().tab, 'overview');
}

run('comparer face to face', async () => {
	const page = await openEight([]);
	checkFrame(page);
	await checkDuel(page);
	await page.choose('la-frame-main', 'ergopti');
	await checkTabs(page);
});
