// tools/test/analyzer-comparer/details-bars.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Hand And Stacked Figures
 * DESCRIPTION:
 * The hand balance bars and the two stacked figures, read as a viewer reads
 * them: what each draws for the results shown, in which order, and past the cap.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, corpusOf, strings } = require('../lib/comparer-mount.cjs');
const { plain, variant, barRows, barName, names, mountFigures } = require('./details-helpers.cjs');

const pct = (value) => `${value.toFixed(1)}%`;

/** QWERTY is shown, bépo compared with, « half » lacks a letter. */
function checkRowState(row, result) {
	const id = result.layout.id;
	assert.equal(row.classList.contains('la-selected'), id === 'qwerty', id);
	assert.equal(row.classList.contains('la-versus'), id === 'bepo', id);
	assert.equal(row.classList.contains('la-incomplete'), id === 'half', id);
	const { name } = result.layout;
	assert.equal(
		row.querySelector('th').textContent,
		id === 'half' ? `${name} incomplete: lacks e` : name
	);
}

function checkHands(page, results) {
	const byName = new Map(results.map((r) => [r.layout.name, r]));
	const rows = barRows(page.$('la-hands'));
	const drawn = rows.map((row) => byName.get(barName(row)));
	assert.equal(drawn.length, results.length);
	// The most balanced first, the incomplete layout last.
	const complete = drawn.slice(0, -1).map((r) => r.metrics.hand_imbalance);
	assert.deepEqual(
		complete,
		[...complete].sort((a, b) => a - b)
	);
	assert.equal(drawn.at(-1).layout.id, 'half');
	assert.notDeepEqual(
		drawn.map((r) => r.layout.id),
		results.map((r) => r.layout.id),
		'the data must tell the balance order from the ranking'
	);
	const legend = page.$('la-hands-legend').querySelectorAll('li');
	assert.deepEqual(
		legend.map((li) => [li.textContent, li.firstElementChild.className]),
		[
			['Left hand', 'la-swatch la-swatch-cat-1'],
			['Right hand', 'la-swatch la-swatch-cat-2']
		]
	);
	assert.equal(legend[0].firstElementChild.getAttribute('aria-hidden'), 'true');
	for (const row of rows) {
		const r = byName.get(barName(row));
		const { left, right } = r.hands;
		const track = row.querySelector('.la-chart-track');
		assert.equal(row.getAttribute('role'), 'row');
		assert.ok(row.classList.contains('la-clickable'));
		assert.equal(row.querySelector('.la-chart-name').type, 'button');
		assert.equal(track.className, 'la-chart-track la-stack');
		assert.equal(track.getAttribute('aria-hidden'), 'true');
		const [a, b, middle] = track.children;
		assert.deepEqual(
			[a.className, a.style.left, a.style.width],
			['la-bar la-seg la-seg-1', '0', `${left}%`]
		);
		assert.deepEqual(
			[b.className, b.style.left, b.style.width],
			['la-bar la-seg la-seg-2', `${left}%`, `${right}%`]
		);
		assert.deepEqual([middle.className, middle.style.left], ['la-target', '50%']);
		const value = row.querySelector('.la-chart-value');
		assert.equal(value.firstChild.textContent, `${pct(left)} · ${pct(right)}`);
		assert.equal(
			value.querySelector('.la-sr-only').textContent,
			` (Left hand ${pct(left)}, Right hand ${pct(right)})`
		);
		assert.equal(row.title, `${r.layout.name}: Left hand ${pct(left)}, Right hand ${pct(right)}`);
		checkRowState(row, r);
	}
}

/** One stacked figure: its legend, its bars and its folded table. */
function checkStacked(page, results, spec) {
	const figure = page.$(spec.box);
	const [legend, bars, fold] = figure.children;
	assert.equal(figure.children.length, 3);
	assert.equal(legend.className, 'la-legend');
	assert.deepEqual(
		legend.querySelectorAll('li').map((li) => [li.textContent, li.firstElementChild.className]),
		spec.parts.map(([, label], i) => [label, `la-swatch la-swatch-cat-${i + 1}`])
	);
	assert.equal(bars.getAttribute('aria-labelledby'), `${spec.box}-label`);
	assert.equal(bars.className, 'la-bars');
	assert.equal(bars.getAttribute('role'), 'table');
	const rows = barRows(bars);
	assert.deepEqual(
		rows.map(barName),
		results.map((r) => r.layout.name)
	);
	rows.forEach((row, at) => {
		const r = results[at];
		const shares = spec.parts.map(([id]) => spec.value(r, id));
		const track = row.querySelector('.la-chart-track');
		assert.equal(track.className, 'la-chart-track la-stack');
		let start = 0;
		assert.deepEqual(
			track.children.map((s) => [s.className, s.style.left, s.style.width]),
			shares.map((share, i) => {
				const out = [`la-bar la-seg la-seg-${i + 1}`, `${start}%`, `${share}%`];
				start += share;
				return out;
			})
		);
		const said = spec.parts.map(([, label], i) => `${label} ${pct(shares[i])}`).join(', ');
		const value = row.querySelector('.la-chart-value');
		const written = spec.written ? pct(spec.value(r, spec.written)) : '';
		assert.equal(value.textContent, `${written} (${said})`);
		assert.equal(value.querySelector('.la-sr-only').textContent, ` (${said})`);
		assert.equal(row.title, `${r.layout.name}: ${said}`);
		checkRowState(row, r);
	});
	assert.equal(fold.tagName, 'DETAILS');
	assert.equal(fold.className, 'la-section');
	const [summary, wrap] = fold.children;
	assert.equal(summary.textContent, 'The values as a table');
	assert.equal(summary.id, `la-table-${spec.name}-name`);
	assert.equal(wrap.className, 'la-table-wrap');
	assert.equal(wrap.getAttribute('tabindex'), '0');
	assert.equal(wrap.getAttribute('aria-labelledby'), `${spec.box}-label ${summary.id}`);
	const table = wrap.firstElementChild;
	assert.equal(table.id, `la-table-${spec.name}`);
	assert.equal(table.className, 'la-table');
}

/** The table of a stacked figure, and its sort by the head's buttons. */
async function checkStackedTable(page, results, spec) {
	const table = () => page.$(`la-table-${spec.name}`);
	assert.deepEqual(
		table()
			.querySelectorAll('thead button')
			.map((b) => b.textContent),
		['Layout', ...spec.parts.map(([, label]) => label), 'Rank']
	);
	table()
		.querySelectorAll('tbody tr')
		.forEach((tr, at) => {
			const r = results[at];
			assert.deepEqual(
				tr.querySelectorAll('td').map((td) => td.textContent),
				[...spec.parts.map(([id]) => pct(spec.value(r, id))), String(r.rank)]
			);
			assert.equal(tr.querySelectorAll('td').at(-1).className, 'la-rank');
		});
	const sortBy = async (key) => page.press(table().querySelector(`button[data-sort="${key}"]`));
	await sortBy('name');
	const alphabetical = results.map((r) => r.layout.name).sort((a, b) => a.localeCompare(b));
	assert.deepEqual(names(table()), alphabetical);
	const [first] = spec.parts[2];
	await sortBy(first);
	assert.deepEqual(
		names(table()),
		[...results]
			.sort((a, b) => spec.value(b, first) - spec.value(a, first))
			.map((r) => r.layout.name)
	);
	// A number column starts with the largest.
	await sortBy('rank');
	assert.deepEqual(names(table()), results.map((r) => r.layout.name).reverse());
}

/** The two stacked figures and what each splits its bars into. */
function stackedSpecs() {
	const trigrams = {
		box: 'la-trigram-mix',
		name: 'trigram_mix',
		parts: [
			['roll3_in', '3-key inward rolls'],
			['roll3_out', '3-key outward rolls'],
			['alternation', 'Alternation'],
			['redirect', 'Direction changes'],
			['roll_mixed', 'Roll and hand change'],
			['same_finger', 'Same finger twice in a row']
		],
		value: (r, id) => r.trigramClasses[id],
		written: null
	};
	const rows = {
		box: 'la-row-mix',
		name: 'row_mix',
		parts: ['number_row', 'top_row', 'home_row', 'bottom_row'].map((id) => [
			id,
			strings('en')[`layout_analysis.metric.${id}`]
		]),
		value: (r, id) => r.metrics[id],
		written: 'home_row'
	};
	return [
		['trigrams', trigrams],
		['rows', rows]
	];
}

/** Past the charts' cap a note says how many layouts are left out. */
async function checkCap() {
	const layouts = Array.from({ length: 41 }, (_, i) =>
		variant(`c${i}`, `Copy ${String(i).padStart(2, '0')}`, {})
	);
	const page = await mount({
		host: { layouts, corpora: [corpusOf('tiny', 'the dog and the fox. ')] },
		saved: { selected: layouts.map((l) => l.id), tab: 'fingers' }
	});
	const note = 'The first 40 of 41 layouts; the filters show the others.';
	assert.equal(barRows(page.$('la-hands')).length, 40);
	assert.equal(plain(page.$('la-hands-more').textContent), note);
	await page.openView('trigrams');
	const figure = page.$('la-trigram-mix');
	assert.equal(barRows(figure).length, 40);
	assert.equal(plain(figure.children[2].textContent), note);
	assert.equal(figure.children.length, 4);
	assert.equal(page.$('la-table-trigram_mix').querySelectorAll('tbody tr').length, 41);
}

async function main() {
	const { page, results } = await mountFigures();
	checkHands(page, results);
	// Drawn again, nothing is doubled.
	await page.openView('overview');
	await page.openView('fingers');
	assert.equal(barRows(page.$('la-hands')).length, results.length);
	assert.equal(page.$('la-hands-legend').children.length, 2);
	assert.equal(page.document.getElementById('la-hands-more'), null);
	for (const [view, spec] of stackedSpecs()) {
		await page.openView(view);
		checkStacked(page, results, spec);
		await checkStackedTable(page, results, spec);
	}
	await checkCap();
}

main().catch((e) => {
	console.error(e);
	process.exit(1);
});
