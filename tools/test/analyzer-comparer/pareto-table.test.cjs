// tools/test/analyzer-comparer/pareto-table.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Pareto Table Test
 * DESCRIPTION:
 * The table of the Pareto tab: its order, its layers and who beats whom, the
 * frontier alone, a value better the higher, and what each name opens.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { DESIGN, SFB, LSB, percent, attributes, tableOf, openMain } = require('./pareto-group.cjs');

const head = [
	'th[col] Layout',
	`th[col] ${SFB}`,
	`th[col] ${LSB}`,
	'th[col] Pareto layer',
	'th[col] Beaten by'
];

/** The layouts beating one, three named, by rank. */
const beatenBy = (rank, name) => {
	const by = rank.filter((other) => DESIGN.get(name)[6].includes(other));
	return by.length > 3 ? `${by.slice(0, 3).join(', ')} and ${by.length - 3} more` : by.join(', ');
};
/** A layout's row. */
const rowOf = (rank, name) => {
	const [, sfb, lsb, , , layer] = DESIGN.get(name);
	return [
		`th[row] ${name}`,
		`td.la-num ${percent(sfb)}`,
		`td.la-num ${percent(lsb)}`,
		`td.la-rank ${layer === 1 ? '1 (frontier)' : layer}`,
		`td ${beatenBy(rank, name)}`
	];
};

/** By layer, then the better SFB first, then the better rank. */
const orderOf = (rank) => [
	'Main F1',
	'Main F2',
	'Main F3',
	'Main B1',
	'Main B2',
	'Main B4',
	...rank.filter((name) => name.startsWith('Main T'))
];

/** Every layout, its values, its layer and who beats it. */
function rows({ $, rank, ranked }) {
	assert.notEqual(ranked('Main T')[0].rank, ranked('Main T')[1].rank);
	assert.deepEqual(tableOf($('la-pareto-table')), [
		head,
		...orderOf(rank).map((name) => rowOf(rank, name))
	]);
	assert.deepEqual(
		$('la-pareto-table').children.map((part) => part.localName),
		['thead', 'tbody']
	);
	const classes = () =>
		$('la-pareto-table')
			.querySelectorAll('tbody tr')
			.map((row) => row.getAttribute('class'));
	assert.deepEqual(classes(), [
		'la-pareto-row-front',
		'la-pareto-row-front',
		'la-pareto-row-front',
		'la-selected',
		'la-versus',
		null,
		null,
		null
	]);
	for (const button of $('la-pareto-table').querySelectorAll('tbody th button'))
		assert.deepEqual(attributes(button), { class: 'la-chart-name', type: 'button' });
}

/** The frontier alone, with the detailed layout kept. */
async function frontierOnly({ $, press, saved, rank }) {
	await press('la-pareto-front');
	assert.deepEqual(tableOf($('la-pareto-table')), [
		head,
		...orderOf(rank)
			.slice(0, 4)
			.map((name) => rowOf(rank, name))
	]);
	assert.equal(saved().pareto.frontOnly, true);
	await press('la-pareto-front');
	assert.equal(tableOf($('la-pareto-table')).length, 9);
}

/** The mark, better the higher, against the same LSB. */
async function higherIsBetter({ $, words, svg, choose, frame, ranked, engine }) {
	await frame('Main T1', '');
	await choose('la-pareto-x', 'mark');
	const marksOf = ranked('Main').map((r) => r.score.mark);
	const best = Math.max(...marksOf);
	const worst = Math.min(...marksOf);
	assert.deepEqual(
		svg('.la-pareto-tick')
			.slice(0, 2)
			.map((node) => [node.textContent, node.getAttribute('x')]),
		[
			[worst.toFixed(1), '56'],
			[best.toFixed(1), '612']
		]
	);
	assert.equal(words('la-pareto-spread-label'), 'Where the layout stands on Global score');
	const t1 = ranked('Main T1')[0].score.mark;
	assert.ok(
		words('la-pareto-spread-text').startsWith(
			`Main T1: ${t1.toFixed(1)}, better than ${marksOf.filter((mark) => mark < t1).length} of the other 7 layouts.`
		),
		words('la-pareto-spread-text')
	);
	const layers = new Map(
		engine
			.pareto(
				ranked('Main').map((r) => ({ id: r.layout.id, values: [r.score.mark, r.metrics.lsb] })),
				['higher', 'lower']
			)
			.map((entry) => [entry.id, entry.layer])
	);
	assert.ok(new Set(layers.values()).size > 1);
	const byMark = ranked('Main')
		.slice()
		.sort((a, b) => layers.get(a.layout.id) - layers.get(b.layout.id) || a.rank - b.rank);
	assert.deepEqual(
		tableOf($('la-pareto-table'))
			.slice(1)
			.map((row) => row.slice(0, 2)),
		byMark.map((r) => [`th[row] ${r.layout.name}`, `td.la-num ${r.score.mark.toFixed(1)}`])
	);
}

/** No layout shown: every figure is emptied. */
async function nothingShown({ $, words, filter }) {
	await filter('no such layout');
	assert.equal(words('la-pareto-summary'), 'Choose a corpus and at least one layout.');
	for (const id of [
		'la-pareto-chart',
		'la-pareto-spread',
		'la-pareto-spread-text',
		'la-pareto-quantiles',
		'la-pareto-quantiles-label',
		'la-pareto-table'
	])
		assert.equal($(id).childNodes.length, 0, `${id} is emptied`);
}

/** A row's name opens its details. */
async function nameOpensDetails({ $, filter, press }) {
	await filter('main');
	const row = $('la-pareto-table')
		.querySelectorAll('button')
		.find((button) => button.textContent === 'Main B4');
	await press(row);
	assert.equal($('la-frame-main').value, 'main_b4');
	assert.equal($('view_details').hidden, false);
}

/** The frame shows where its two layouts are read. */
async function framedViews({ $, openView }) {
	const framed = {
		overview: false,
		table: false,
		analysers: false,
		heatmaps: false,
		pareto: true,
		trace: true,
		details: true
	};
	for (const [view, shown] of Object.entries(framed)) {
		await openView(view);
		assert.equal($('la-frame').hidden, !shown, `the frame on ${view}`);
	}
}

async function main() {
	const page = await openMain();
	rows(page);
	await frontierOnly(page);
	await higherIsBetter(page);
	await nothingShown(page);
	await nameOpensDetails(page);
	await framedViews(page);
	console.log('comparer Pareto table: ok');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
