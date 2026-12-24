// tools/test/analyzer-comparer/table-figures.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Themed Figures and Worst N-grams
 * DESCRIPTION:
 * Drives the mounted Comparer's metric charts and their tables, the finger load
 * table and the worst n-grams of the layout in detail: order, bars, marks,
 * sorting and what each row says.
 *
 * FEATURES & RATIONALE:
 * 1. Numbers come from the results the page hands its listeners and from the
 *    engine's public API; orders are checked as properties of the rows.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, corpusOf, someLayouts, strings, read } = require('../lib/comparer-mount.cjs');

const EN = strings('en');
const S = (key, values = {}) => {
	assert.ok(EN[key], `no string ${key}`);
	return Object.entries(values).reduce(
		(text, [name, value]) => text.split(`{${name}}`).join(String(value)),
		EN[key]
	);
};
const info = () => read('window.LAYOUT_ANALYSIS_INFO');
const percent = (value) => info().measure(value, 1, '%');

/** A heat table's rows, without the ideal one. */
const bodyRows = (page, id) =>
	page.all(`#${id} tbody tr`).filter((r) => !r.classList.contains('la-ideal-row'));
const nameOf = (row) => row.querySelector('.la-row-name, .la-chart-name').textContent;
const headers = (page, id) => page.all(`#${id} thead th`);
const sortButton = (page, id, key) => page.one(`#${id} thead button[data-sort="${key}"]`);
const sorts = (page, id) => headers(page, id).map((th) => th.getAttribute('aria-sort'));

/** The rows of a figure: complete first, then the better value, then the rank. */
function assertFigureOrder(results, better, label) {
	for (let i = 1; i < results.length; i++) {
		const [a, b] = [results[i - 1], results[i]];
		if (a.result.incomplete !== b.result.incomplete) {
			assert.equal(b.result.incomplete, true, `${label}: complete layouts come first`);
			continue;
		}
		const gain = better === 'lower' ? b.value - a.value : a.value - b.value;
		assert.ok(gain >= 0, `${label}: the better value comes first`);
		if (gain === 0) assert.ok(a.result.rank < b.result.rank, `${label}: a tie goes by rank`);
	}
}

async function figures() {
	const page = await mount({
		search: '?details=bepo&versus=ergol',
		before: (p) => {
			const host = globalThis.LAYOUT_ANALYSIS_HOST;
			const qwerty = read('LAYOUT_ANALYSIS')
				.libraryLayouts()
				.find((l) => l.id === 'qwerty');
			const rows = { ...qwerty.rows };
			delete rows.KeyE;
			host.layouts = [{ id: 'hole', name: 'Hole', rows, dead: qwerty.dead }];
			const key = read('window.LAYOUT_ANALYSIS_FILES.SETTINGS_KEY');
			const selected = someLayouts(41).concat('hole');
			p.localStorage.setItem(key, JSON.stringify({ selected, selectionChosen: true }));
		}
	});
	const E = read('LAYOUT_ANALYSIS');
	let results;
	page.comparer.onResults((list) => (results = list));
	const byName = (name) => results.find((r) => r.layout.name === name);
	const byId = (id) => results.find((r) => r.layout.id === id).layout.name;
	assert.equal(results.length, 42);
	await page.openView('fingers');

	// One chart per metric, the first forty layouts, the better first.
	const metrics = page.comparer && page.api.tabMetrics();
	const chart = (id) => page.one(`#la-chart-${id}`).parentNode;
	const barsOf = (id) => chart(id).querySelectorAll('tbody tr, table tr');
	const checkChart = (id) => {
		const section = chart(id);
		const heading = page.$(`la-chart-${id}`);
		const unit = info().metricUnit(id);
		assert.equal(section.className, 'la-figure');
		assert.equal(section.getAttribute('aria-labelledby'), heading.id);
		assert.ok(
			heading.textContent.startsWith(`${S(`layout_analysis.metric.${id}`)} (${unit})`),
			heading.textContent
		);
		assert.ok(heading.querySelector('.la-info'), `${id} says where it comes from`);
		const better = E.METRICS[id].better;
		const direction = section.querySelector('.la-direction');
		assert.equal(direction.className, 'la-muted la-direction');
		assert.equal(
			direction.textContent,
			better === 'none'
				? S('layout_analysis.details.verdict_none')
				: S(`layout_analysis.analysers.better.${better}`)
		);
		assert.equal(section.querySelector('table').getAttribute('aria-labelledby'), heading.id);
		const bars = barsOf(id);
		assert.equal(bars.length, 40);
		const shown = bars.map((row) => {
			const result = byName(nameOf(row));
			return { row, result, value: result.metrics[id] };
		});
		assertFigureOrder(shown, better, id);
		// The two left out are no better than the last one drawn.
		const rest = results.filter((r) => !shown.some((s) => s.result === r));
		assertFigureOrder(
			[shown[39]].concat(
				rest
					.map((result) => ({ result, value: result.metrics[id] }))
					.sort((a, b) => Number(a.result.incomplete) - Number(b.result.incomplete))
					.slice(0, 1)
			),
			better,
			id
		);
		const longest = Math.max(...shown.map((s) => s.value));
		for (const { row, result, value } of shown) {
			const text = info().measure(value, E.metricDigits(id), unit);
			const bar = row.querySelector('.la-bar');
			assert.equal(bar.style.left, '0');
			const width = Number(bar.style.width.replace('%', ''));
			assert.ok(Math.abs(width - (longest > 0 ? (value / longest) * 100 : 0)) < 1e-9, id);
			assert.equal(row.querySelector('.la-chart-value').textContent, text);
			assert.ok(row.title.startsWith(`${result.layout.name}: ${text}`), row.title);
		}
		assert.equal(
			section.querySelector('p.la-muted:not(.la-direction)').textContent,
			S('layout_analysis.chart.more', { shown: 40, total: 42 })
		);
	};
	for (const id of metrics.fingers) checkChart(id);
	assert.equal(page.all('#la-charts-fingers > .la-figure').length, metrics.fingers.length + 1);

	// The person's own layout in the accent colour, flagged as incomplete in words.
	await page.openView('bigrams');
	for (const id of metrics.bigrams) checkChart(id);
	assert.ok(
		metrics.bigrams.some((id) => E.METRICS[id].better === 'higher') &&
			metrics.bigrams.some((id) => E.METRICS[id].better === 'none')
	);
	const flag = () =>
		S('layout_analysis.incomplete.flag', {
			chars: byName('Hole').coverage.missingRequired.join(' ')
		});

	// The tab's own table: every layout, by rank until a column is chosen.
	const table = 'la-table-bigrams';
	const region = page.$(table).parentNode;
	assert.equal(region.className, 'la-table-wrap');
	assert.equal(region.tabIndex, 0);
	assert.equal(region.getAttribute('aria-labelledby'), `${table}-label`);
	assert.equal(page.text(`${table}-label`), S('layout_analysis.heat.table'));
	assert.equal(region.parentNode.className, 'la-figure');
	assert.equal(page.$(table).className, 'la-table');
	const tableNames = () => page.all(`#${table} tbody tr`).map(nameOf);
	const ranked = results.map((r) => r.layout.name);
	assert.deepEqual(tableNames(), ranked);
	assert.deepEqual(
		headers(page, table).map((th) => th.querySelector('.la-sort').dataset.sort),
		['rank', 'name', 'score', ...metrics.bigrams]
	);
	await page.press(sortButton(page, table, 'name'));
	const alphabetical = ranked.slice().sort((a, b) => a.localeCompare(b));
	assert.deepEqual(tableNames(), alphabetical);
	// The sort is kept when the tab is drawn again.
	await page.openView('fingers');
	await page.openView('bigrams');
	assert.deepEqual(tableNames(), alphabetical);

	// The finger load table: the ideal first, then every layout by rank.
	await page.openView('fingers');
	const finger = 'la-finger-table';
	const fingers = Object.keys(results[0].idealLoad);
	const ideal = results[0].idealLoad;
	const keys = ['name', ...fingers, 'finger_imbalance', 'rank'];
	assert.deepEqual(
		headers(page, finger).map((th) => th.textContent),
		[
			S('layout_analysis.table.layout'),
			...fingers.map((id) => S(`layout_analysis.finger.${id}`)),
			S('layout_analysis.metric.finger_imbalance'),
			S('layout_analysis.table.rank')
		]
	);
	const only = (key, order) => keys.map((k) => (k === key ? order : null));
	assert.deepEqual(sorts(page, finger), only('rank', 'ascending'));
	const idealRow = page.one(`#${finger} tbody tr`);
	assert.equal(idealRow.className, 'la-ideal-row');
	assert.equal(idealRow.firstChild.scope, 'row');
	assert.deepEqual(
		Array.from(idealRow.children, (c) => c.textContent),
		[S('layout_analysis.details.ideal_mark'), ...fingers.map((id) => percent(ideal[id])), '', '']
	);
	const rows = () => bodyRows(page, finger);
	assert.deepEqual(rows().map(nameOf), ranked);
	const extent = Math.max(
		...results.flatMap((r) => fingers.map((id) => Math.abs(r.fingerShares[id] - ideal[id])))
	);
	const signs = new Set();
	for (const row of rows()) {
		const result = byName(nameOf(row));
		const cells = Array.from(row.children).slice(1);
		assert.equal(cells.length, fingers.length + 2);
		fingers.forEach((id, at) => {
			const cell = cells[at];
			const value = result.fingerShares[id];
			const off = value - ideal[id];
			const gap = Math.abs(off) < 0.05 ? 0 : off;
			const signed = `${gap > 0 ? '+' : ''}${info().format(gap, 1)}`;
			const side = gap > 0 ? 'la-cell-over' : gap < 0 ? 'la-cell-under' : '';
			signs.add(side);
			assert.equal(cell.className.trim(), `la-cell ${side}`.trim());
			assert.equal(cell.textContent, `${percent(value)}${signed}`);
			assert.equal(cell.querySelector('small.la-gap').textContent, signed);
			assert.equal(
				cell.title,
				`${S(`layout_analysis.finger.${id}`)}: ${percent(value)} (${S(
					'layout_analysis.details.ideal_mark'
				)} ${percent(ideal[id])}, ${signed})`
			);
			const share = Number(cell.style.getPropertyValue('--la-share').replace('%', ''));
			assert.ok(Math.abs(share - (Math.abs(gap) / extent) * 100) <= 0.5, `${share}`);
		});
		assert.equal(cells.at(-2).textContent, info().measure(result.metrics.finger_imbalance, 2, '%'));
		assert.equal(cells.at(-1).textContent, String(result.rank));
		assert.equal(cells.at(-1).className, 'la-rank');
		const head = row.firstChild;
		assert.equal(head.scope, 'row');
		assert.equal(head.className, 'la-name-col');
		assert.equal(head.querySelector('button').type, 'button');
		assert.equal(row.classList.contains('la-selected'), result.layout.id === 'bepo');
		assert.equal(
			head.textContent,
			result.incomplete ? `${result.layout.name} ${flag()}` : result.layout.name
		);
	}
	assert.ok(signs.has('la-cell-over') && signs.has('la-cell-under'));

	// A header sorts: a name from A, a share from the largest, again the other way.
	await page.press(sortButton(page, finger, 'name'));
	assert.deepEqual(rows().map(nameOf), alphabetical);
	assert.deepEqual(sorts(page, finger), only('name', 'ascending'));
	await page.press(sortButton(page, finger, 'name'));
	assert.deepEqual(rows().map(nameOf), alphabetical.slice().reverse());
	const shares = () => rows().map((r) => byName(nameOf(r)).fingerShares.lp);
	await page.press(sortButton(page, finger, 'lp'));
	assert.deepEqual(
		shares(),
		shares().sort((a, b) => b - a)
	);
	assert.deepEqual(sorts(page, finger), only('lp', 'descending'));
	await page.press(sortButton(page, finger, 'lp'));
	assert.deepEqual(
		shares(),
		shares().sort((a, b) => a - b)
	);
	await page.press(sortButton(page, finger, 'finger_imbalance'));
	const loads = rows().map((r) => byName(nameOf(r)).metrics.finger_imbalance);
	assert.deepEqual(
		loads,
		loads.slice().sort((a, b) => b - a)
	);
	await page.press(sortButton(page, finger, 'rank'));
	await page.press(sortButton(page, finger, 'rank'));
	assert.deepEqual(rows().map(nameOf), ranked);

	// The marks of the bars: the layout in detail, the one compared, the person's own.
	await page.choose('la-row-name', byId('bepo'));
	await page.openView('fingers');
	const chosen = () => page.one('#la-chart-finger_imbalance').parentNode.querySelector('tr');
	assert.ok(chosen().classList.contains('la-selected'));
	assert.ok(!chosen().classList.contains('la-versus'));
	assert.ok(!chosen().classList.contains('la-incomplete'));
	assert.equal(chosen().querySelector('.la-bar').className, 'la-bar la-bar-score');
	await page.choose('la-row-name', byId('ergol'));
	await page.openView('fingers');
	assert.ok(chosen().classList.contains('la-versus'));
	assert.ok(!chosen().classList.contains('la-selected'));
	await page.choose('la-row-name', 'Hole');
	await page.openView('fingers');
	assert.equal(chosen().querySelector('.la-bar').className, 'la-bar la-bar-mine');
	assert.ok(chosen().classList.contains('la-incomplete'));
	assert.equal(chosen().querySelector('.la-chart-label').textContent, `Hole ${flag()}`);
	assert.equal(
		chosen().title,
		`Hole: ${percent(0).replace('0.0', info().format(byName('Hole').metrics.finger_imbalance, 2))} (${flag()})`
	);
	// Every layout shown: no « more » line.
	assert.equal(chart('finger_imbalance').querySelector('p.la-muted:not(.la-direction)'), null);

	// Nothing kept by the filters: no figure and no table.
	await page.choose('la-row-name', 'no layout is called so');
	await page.openView('fingers');
	assert.equal(page.all('#la-charts-fingers > *').length, 0);
	assert.equal(page.all(`#${finger} > *`).length, 0);
	await page.choose('la-row-name', '');

	// A row of a heat table opens the layout's details.
	await page.openView('fingers');
	const target = rows().find((r) => nameOf(r) === byId('ergol'));
	await page.press(target.children[1]);
	assert.equal(page.one('#view_details').hidden, false);
	await page.openView('fingers');
	assert.equal(nameOf(rows().find((r) => r.classList.contains('la-selected'))), byId('ergol'));
}

/** A text of one finger, and of the ngrams of one, on QWERTY. */
async function edges() {
	// Every word types « e d » with one finger: more words than a row lists.
	const WORDS = 'bed red fed led wed med ned ted zed ped shed sled bred fled pled ';
	const none = { lp: 0, lr: 0, lm: 0, li: 100, ri: 0, rm: 0, rr: 0, rp: 0 };
	let texts;
	const page = await mount({
		search: '?details=qwerty',
		saved: { selected: ['qwerty'], idealLoad: none },
		before: () => {
			const bare = corpusOf('bare', WORDS);
			delete bare.tables.words;
			texts = [
				corpusOf('one', 'ffff'.repeat(50)),
				corpusOf('rare', `${'f'.repeat(1999)}a`),
				corpusOf('words', WORDS.repeat(3)),
				bare
			];
			globalThis.LAYOUT_ANALYSIS_HOST.corpora = texts;
		}
	});
	const E = read('LAYOUT_ANALYSIS');
	let results;
	page.comparer.onResults((list) => (results = list));
	const cells = () => bodyRows(page, 'la-finger-table')[0].children;
	const gaps = () =>
		Array.from(cells())
			.slice(1, 9)
			.map((c) => [c.querySelector('small').textContent, c.className.trim()]);

	// The load is exactly the ideal: no gap, no colour, and bars of a zero metric stay empty.
	await page.openView('fingers');
	assert.equal(results[0].fingerShares.li, 100);
	assert.deepEqual(gaps(), Array(8).fill(['0.0', 'la-cell']));
	for (const cell of Array.from(cells()).slice(1, 9))
		assert.equal(cell.style.getPropertyValue('--la-share'), '0%');
	await page.openView('bigrams');
	assert.equal(results[0].metrics.sfb, 0);
	assert.equal(page.one('#la-chart-sfb').parentNode.querySelector('.la-bar').style.width, '0%');
	assert.equal(page.one('#la-chart-sfb').parentNode.querySelector('p:not(.la-direction)'), null);

	// One press in 2000: a gap of 0.05 is written, a smaller one is none.
	await page.choose('la-corpus', 'rare');
	await page.openView('fingers');
	assert.equal(results[0].fingerShares.lp, 0.05);
	assert.deepEqual(gaps()[0], [`+${info().format(0.05, 1)}`, 'la-cell la-cell-over']);
	assert.deepEqual(gaps()[3], ['0.0', 'la-cell']);

	// The worst n-grams of the layout in detail, on a board of its own.
	await page.choose('la-corpus', 'words');
	await page.openView('chains');
	const qwerty = E.libraryLayouts().find((l) => l.id === 'qwerty');
	const tables = texts[2].tables;
	const groups = E.analyse(qwerty, tables, { keyboard: 'iso', keyGroups: true }).topGroups;
	assert.equal(
		page.text('la-ngrams-caption'),
		S('layout_analysis.ngrams.caption', { layout: qwerty.name })
	);
	const written = page.all('#la-ngrams-list .la-ngram').map((b) => b.getAttribute('aria-label'));
	const WORST = read('window.LAYOUT_ANALYSIS_WORST');
	const expected = WORST.EVENTS.flatMap((event) =>
		(groups[event] || [])
			.slice(0, WORST.DEFAULT_LIMIT)
			.map(
				(g) =>
					`${g.keys.map((code) => WORST.keyLabel(qwerty, code)).join(' ')}: ${info().measure(g.share, 2, '%')}`
			)
	);
	assert.ok(expected.length > 0);
	assert.deepEqual(written, expected);
	const board = page.$('la-ngrams-board');
	const key = (code) => board.querySelector(`[data-key-id="${code}"] .keyviz-button`);
	assert.ok(key('KeyE').getAttribute('aria-description').startsWith('e;'));
	assert.ok(!board.classList.contains('la-heatmap-diff'));

	// A row shows its keys on that board, and lists the corpus's words typing them.
	const row = page
		.all('#la-ngrams-list .la-ngram')
		.find((b) => b.getAttribute('aria-label').startsWith('e d:'));
	await page.fire(row, 'focus');
	const lit = () =>
		board.querySelectorAll('.la-ngram-key').map((k) => k.closest('[data-key-id]').dataset.keyId);
	assert.deepEqual(lit().sort(), ['KeyD', 'KeyE']);
	const words = row.parentNode.querySelector('.la-ngram-words');
	await page.press(words);
	const hits = E.wordsWithKeys(qwerty, tables.words, ['KeyE', 'KeyD'], {
		keyboard: 'iso',
		limit: 12
	});
	assert.equal(hits.words.length, 12);
	assert.equal(
		row.parentNode.querySelector('.la-ngram-found').textContent,
		S('layout_analysis.trace.words_found', {
			words: hits.words.map((w) => w.word).join(', '),
			count: hits.occurrences
		})
	);

	// A corpus without a word table offers no words.
	await page.choose('la-corpus', 'bare');
	await page.openView('chains');
	assert.ok(page.all('#la-ngrams-list .la-ngram').length > 0);
	assert.equal(page.all('#la-ngrams-list .la-ngram-words').length, 0);
}

async function main() {
	await figures();
	await edges();
	console.log('OK analyzer-comparer/table-figures');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
