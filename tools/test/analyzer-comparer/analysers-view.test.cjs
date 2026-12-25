// tools/test/analyzer-comparer/analysers-view.test.cjs

/**
 * ==============================================================================
 * MODULE: Other Analysers View Drawing
 * DESCRIPTION:
 * What the view of comparer/analyser_tab.js shows of a comparison: its refusals,
 * the columns of each analyser, the cells and the best layouts it keeps.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	ANALYSERS,
	PARTS_PER_LAYOUT,
	TABLES,
	word,
	fill,
	computing,
	world,
	drain,
	layout,
	open,
	scoredView,
	run
} = require('./analysers-view.cjs');

function refusals() {
	const tab = window.LAYOUT_ANALYSER_TAB;
	const element = () => document.createElement('div');
	const real = window.LAYOUT_ANALYSIS_COMPARER;
	for (const container of [null, {}])
		assert.throws(() => tab.attach(container, { comparer: { onResults() {} } }), {
			message: 'analyser_tab: attach needs an element'
		});
	window.LAYOUT_ANALYSIS_COMPARER = undefined;
	for (const options of [undefined, { comparer: {} }])
		assert.throws(() => tab.attach(element(), options), {
			message: 'analyser_tab: no Comparer to follow'
		});
	// The page's own Comparer is followed when none is given.
	let followed = 0;
	window.LAYOUT_ANALYSIS_COMPARER = { onResults: () => followed++ };
	tab.attach(element());
	assert.equal(followed, 1);
	window.LAYOUT_ANALYSIS_COMPARER = real;
}

function skeletonAndWaiting() {
	const view = open();
	const section = view.one('section.la-analysers');
	assert.equal(view.container.hidden, false);
	assert.deepEqual(
		section.children.map((c) => `${c.localName}.${c.className}`),
		[
			'h2.',
			'p.la-muted',
			'label.la-filter-field',
			'p.la-muted',
			'p.la-muted',
			'section.la-table-wrap'
		]
	);
	assert.equal(view.one('h2').hasAttribute('class'), false);
	assert.equal(view.one('section.la-table-wrap').getAttribute('tabindex'), '0');
	assert.equal(view.one('table').className, 'la-table la-heat-table la-analysers-table');
	assert.equal(view.one('select').id, 'la-analysers-view');
	assert.equal(view.one('table').children.length, 0);
	// Until a comparison arrives the label says nothing.
	assert.equal(view.one('label').textContent, '');
	assert.ok(view.entry.observer.targets.has(section), 'the view watches when it is shown');

	// Not on screen: drawn, nothing scored.
	view.show(false);
	view.compare([layout('a', 80, 3), layout('b', 70, 2)]);
	assert.equal(world.queue.length, 0);
	assert.equal(world.calls.length, 0);
	assert.equal(view.one('h2').textContent, word('title'));
	assert.equal(view.intro(), word('intro'));
	assert.equal(view.one('label').childNodes[0].textContent, word('view'));
	assert.deepEqual(
		view.all('option').map((o) => [o.value, o.textContent]),
		[
			['scores', word('view_scores')],
			['ranks', word('view_ranks')]
		]
	);
	assert.equal(view.one('select').value, 'scores');
	assert.deepEqual(
		view.all('option').map((o) => o.hasAttribute('class')),
		[false, false]
	);
	assert.equal(
		view.one('section.la-table-wrap').getAttribute('aria-label'),
		`${word('title')} · ${word('view_scores')}`
	);
	assert.equal(view.caption(), '');
	assert.equal(view.status(), computing(0, 2));
	assert.deepEqual(view.names(), ['Name a', 'Name b']);
	assert.deepEqual(
		view.cells('a').map((td) => [td.textContent, td.className, td.hasAttribute('title')]),
		Array(PARTS_PER_LAYOUT).fill(['…', 'la-num', false])
	);
	assert.deepEqual(view.tab.summary(), { count: 2, firsts: [] });
	assert.equal(view.scored(), 0);
}

function header() {
	const view = scoredView([layout('a', 80, 3)]);
	const [top, sub] = view.all('thead tr');
	const [corner, ...groups] = top.children;
	assert.deepEqual([corner.textContent, corner.scope], [word('layout'), 'col']);
	assert.equal(corner.localName, 'th');
	assert.equal(corner.hasAttribute('class'), false);
	const fidelities = ['exact', 'close', 'approximate'];
	const better = ['higher', 'lower', 'none'];
	groups.forEach((th, i) => {
		assert.equal(th.localName, 'th');
		assert.equal(th.className, 'la-analyser');
		assert.equal(th.scope, 'colgroup');
		assert.equal(th.colSpan, 2);
		assert.equal(th.childNodes[0].textContent, ANALYSERS[i].name);
		assert.equal(th.querySelector('button.la-info').dataset.info, `analyser.${ANALYSERS[i].id}`);
		assert.deepEqual(
			Array.from(th.querySelectorAll('small'), (s) => [s.className, s.textContent]),
			[
				['la-muted', word(`better.${better[i]}`)],
				['la-muted la-fidelity', word(`fidelity.${fidelities[i]}`)]
			]
		);
	});
	assert.equal(groups.length, 3);
	const [blank, ...columns] = sub.children;
	assert.deepEqual([blank.localName, blank.textContent], ['td', '']);
	assert.deepEqual(
		columns.map((th) => [th.localName, th.className, th.scope, th.textContent]),
		ANALYSERS.flatMap(() =>
			[word('official'), word('custom')].map((label) => ['th', 'la-sortable', 'col', label])
		)
	);
	assert.deepEqual(
		view.all('thead button.la-sort').map((b) => [b.dataset.sort, b.type]),
		['kla.official', 'kla.custom', 'carpalx.official', 'carpalx.custom'].map((k) => [k, 'button'])
	);
	const row = view.one('tbody th');
	assert.deepEqual([row.className, row.scope], ['la-name', 'row']);
}

function cells() {
	const own = { b: { ...TABLES } };
	const view = scoredView(
		[layout('a', [81.5, 60], 3), layout('b', 70, 2, { kla: 'close', carpalx: 'approximate' })],
		{ own, keyboard: 'ansi' }
	);
	const stats = 'SFB 5.0% · Rolls 6.0%';
	assert.deepEqual(
		view.cells('a').map((td) => td.textContent),
		['81.5%', '60.0%', '3.00\u00a0points', '3.00\u00a0points', stats, stats]
	);
	// A cell says its own fidelity only where it differs from its header's.
	assert.deepEqual(
		view.cells('a').map((td) => td.getAttribute('title')),
		[
			null,
			null,
			word('fidelity.exact'),
			word('fidelity.exact'),
			word('fidelity.exact'),
			word('fidelity.exact')
		]
	);
	assert.deepEqual(
		view.cells('b').map((td) => td.getAttribute('title')),
		[
			word('fidelity.close'),
			word('fidelity.close'),
			word('fidelity.approximate'),
			word('fidelity.approximate'),
			word('fidelity.exact'),
			word('fidelity.exact')
		]
	);
	assert.equal(view.status(), '');
}

function scorerInputs() {
	const own = { b: { ...TABLES } };
	const view = scoredView(
		[layout('a', [81.5, 60], 3), layout('b', 70, 2, { kla: 'close', carpalx: 'approximate' })],
		{ own, keyboard: 'ansi' }
	);
	// The scorer read each layout on its own tables, the chosen keyboard.
	assert.equal(world.calls.length, 2 * PARTS_PER_LAYOUT);
	assert.deepEqual(
		world.calls.slice(0, PARTS_PER_LAYOUT).map((c) => `${c.id}.${c.options.fingering}`),
		[
			'kla.official',
			'kla.custom',
			'carpalx.official',
			'carpalx.custom',
			'a200.official',
			'a200.custom'
		]
	);
	const last = world.calls.at(-1);
	assert.equal(last.layout.name, 'Name b');
	assert.equal(last.tables, own.b);
	assert.equal(last.options.keyboard, 'ansi');
	assert.equal(last.options.profile, undefined);
	assert.equal(world.asked.at(-1), 'ansi');

	// Without the corpus's tables the header claims no fidelity, nor do cells.
	const bare = scoredView([layout('a', 80, 3, { kla: 'close' })], { tables: null });
	assert.equal(bare.all('.la-fidelity').length, 0);
	assert.deepEqual(
		bare.cells('a').map((td) => td.hasAttribute('title')),
		Array(PARTS_PER_LAYOUT).fill(false)
	);
}

function theBestForty() {
	const many = Array.from({ length: 42 }, (_, i) => layout(`l${i}`, i, i));
	const view = open();
	const ranks = many.map((_, i) => 42 - i);
	const results = view.compare(many, { ranks });
	assert.equal(results[0].rank, 42, "the Comparer's own list is left as it was");
	assert.equal(view.names().length, 40);
	assert.equal(view.names()[0], 'Name l41');
	assert.equal(view.names()[39], 'Name l2');
	assert.equal(view.intro(), `${word('intro')} ${fill('capped', { count: 40, total: 42 })}`);
	view.compare(many.slice(0, 40));
	assert.equal(view.intro(), word('intro'));
}

function malformedComparisons() {
	const view = open();
	assert.throws(
		() => {
			let listener;
			window.LAYOUT_ANALYSER_TAB.attach(document.createElement('div'), {
				comparer: { onResults: (fn) => (listener = fn) }
			});
			listener([], TABLES, { keyboard: 'iso', layouts: new Map() });
		},
		{ message: 'analyser_tab: the Comparer names the tables of each result' }
	);
	view.show(true);
	drain();
	view.compare([layout('a', 1, 1)], { map: new Map() });
	assert.throws(drain, { message: 'analyser_tab: no layout a from the Comparer' });
}

run('analysers view', [
	refusals,
	skeletonAndWaiting,
	header,
	cells,
	scorerInputs,
	theBestForty,
	malformedComparisons
]);
