// packages/analysis/optimizer/tests/web/unit/page_shelf.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Page Results Shelf Tests
 * DESCRIPTION:
 * Holds the shelf of a run: the five best distinct layouts its workers
 * reported, best first, each with its mark, its gain over the start as a bar
 * and in words, the keys it moves, and its buttons to the Editor and the
 * Comparer. The test answers for the worker; QWERTY, the start, marks 100.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { change, openPage, plain, said } = require('../support/optimizer_page.js');

const POINTS = `\u00a0${said('layout_analysis.unit.points')}`;
const opened = [];
const page = openPage({
	workers: true,
	threads: 2,
	library: ['azerty', 'qwerty'],
	host: {
		openEditor: (layout) => opened.push(['editor', plain(layout)]),
		openComparer: (layout) => opened.push(['comparer', plain(layout)])
	}
});

/** Starts a run from QWERTY, whose worker the test answers for; one still going fails first. */
async function startRun(start = 'qwerty') {
	if (page.fail) page.fail();
	if (page.$('lo-start').value !== start) change(page.$('lo-start'), start);
	page.$('lo-run').click();
	await page.clock.advance(0);
	const worker = page.workers.at(-1);
	const { request } = worker.sent[0];
	page.start = request.start;
	const { reference } = page.E.analyse(request.start, request.tables, request.analysis).score;
	const total = (mark) => reference * (2 - mark / 100);
	const send = (data) => worker.onmessage({ data });
	page.fail = () => send({ type: 'error', code: '', message: 'the next test starts' });
	page.report = (mark, layout) =>
		send({
			type: 'progress',
			progress: {
				restart: 0,
				iteration: 1,
				evaluations: 10,
				best: total(mark),
				bestEngine: total(mark),
				startScore: total(100)
			},
			layout,
			change: { share: 0, count: 0, units: [] }
		});
}

/** The start with the characters of each pair of keys traded. */
function traded(...pairs) {
	const layout = { ...plain(page.start), id: 'found', name: 'Found' };
	for (const [a, b] of pairs) [layout.rows[a], layout.rows[b]] = [layout.rows[b], layout.rows[a]];
	return layout;
}
const QW = ['KeyQ', 'KeyW'];
const ER = ['KeyE', 'KeyR'];
const TY = ['KeyT', 'KeyY'];
const UI = ['KeyU', 'KeyI'];
const OP = ['KeyO', 'KeyP'];
const AS = ['KeyA', 'KeyS'];

const items = () => page.$('lo-shelf-list').children;
const facts = (score, gain, count) =>
	said('layout_optimizer.shelf.facts', { score, gain: `${gain}${POINTS}`, count });
/** Each layout's words and the width of its bar. */
const listed = () =>
	items().map((item) => [
		item.querySelector('.lo-shelf-facts').textContent,
		item.querySelector('.lo-shelf-bar').style.getPropertyValue('--lo-shelf')
	]);

test('the shelf shows only once a run has found a layout', async () => {
	assert.equal(page.$('lo-shelf').hidden, true);
	await startRun();
	assert.equal(page.$('lo-shelf').hidden, true);
	page.report(104, traded(QW));
	assert.equal(page.$('lo-shelf').hidden, false);
	await startRun();
	assert.equal(page.$('lo-shelf').hidden, true);
	assert.deepEqual(items(), []);
});

test('each layout has its rank, its name, its bar, its facts and its buttons', async () => {
	await startRun();
	page.report(105, traded(QW, ER));
	const [item] = items();
	const name = said('layout_optimizer.shelf.name', { name: page.start.name, rank: '1' });
	assert.equal(item.className, 'lo-shelf-item');
	assert.equal(item.dataset.rank, '1');
	assert.deepEqual(
		item.children.map((node) => [node.localName, node.className, node.getAttribute('aria-hidden')]),
		[
			['header', 'lo-shelf-head', null],
			['span', 'lo-shelf-bar', 'true'],
			['p', 'lo-shelf-facts', null],
			['div', 'lo-library-actions', null]
		]
	);
	assert.deepEqual(
		item.children[0].children.map((node) => [
			node.localName,
			node.className,
			node.getAttribute('aria-hidden'),
			node.textContent
		]),
		[
			['span', 'lo-shelf-rank', 'true', '#1'],
			['h4', 'lo-shelf-name', null, name]
		]
	);
	assert.deepEqual(
		item
			.querySelectorAll('button')
			.map((button) => [
				button.className,
				button.type,
				button.dataset.shelf,
				button.textContent,
				button.getAttribute('aria-label')
			]),
		['editor', 'comparer'].map((where) => [
			'lo-link',
			'button',
			where,
			said(`layout_optimizer.library.open_${where}`),
			said(`layout_optimizer.library.open_${where}_label`, { name })
		])
	);
});

test('the layouts stand best first, each bar its share of the best gain', async () => {
	await startRun();
	page.report(102, traded(QW));
	page.report(108, traded(QW, ER, TY));
	page.report(104, traded(QW, ER));
	assert.deepEqual(
		listed().map(([words, bar]) => [words, Math.round(Number.parseFloat(bar))]),
		[
			[facts('108.00', '+8.00', '6'), 100],
			[facts('104.00', '+4.00', '4'), 50],
			[facts('102.00', '+2.00', '2'), 25]
		]
	);
	assert.deepEqual(
		items().map((item) => item.dataset.rank),
		['1', '2', '3']
	);
});

test('a layout under the start has an empty bar, beside a gain or alone', async () => {
	await startRun();
	page.report(97, traded(QW));
	assert.deepEqual(listed(), [[facts('97.00', '-3.00', '2'), '0%']]);
	page.report(110, traded(ER));
	assert.deepEqual(listed()[1], [facts('97.00', '-3.00', '2'), '0%']);
});

test('the start itself, found again, gains nothing and moves no key', async () => {
	await startRun();
	page.report(100, traded());
	assert.deepEqual(listed(), [[facts('100.00', '0.00', '0'), '0%']]);
});

test('a layout with the same keys is listed once', async () => {
	await startRun();
	page.report(104, traded(QW));
	page.report(104.5, { ...traded(QW), name: 'Again' });
	assert.deepEqual(
		listed().map(([words]) => words),
		[facts('104.00', '+4.00', '2')]
	);
});

test('the shelf keeps the five best: a sixth drops the lowest', async () => {
	await startRun();
	const marks = () => listed().map(([words]) => /score=([\d.]+)/.exec(words)[1]);
	page.report(103, traded(QW));
	page.report(101, traded(ER));
	page.report(105, traded(TY));
	page.report(104, traded(UI));
	page.report(102, traded(OP));
	assert.deepEqual(marks(), ['105.00', '104.00', '103.00', '102.00', '101.00']);
	page.report(106, traded(AS));
	assert.deepEqual(marks(), ['106.00', '105.00', '104.00', '103.00', '102.00']);
});

test('the space bar never counts as a key the layout moves', async () => {
	await startRun('azerty');
	const layout = traded(QW);
	layout.rows.Space = layout.rows.BracketLeft;
	page.report(104, layout);
	assert.deepEqual(
		listed().map(([words]) => words),
		[facts('104.00', '+4.00', '2')]
	);
});

test('a button opens its own layout where it says, under its rank', async () => {
	await startRun();
	page.report(104, traded(QW));
	page.report(108, traded(ER));
	opened.length = 0;
	items()[1].querySelector('[data-shelf="editor"]').click();
	items()[0].querySelector('[data-shelf="comparer"]').click();
	const kept = (pair, rank) => ({
		...traded(pair),
		id: `found_${rank}`,
		name: said('layout_optimizer.shelf.name', { name: page.start.name, rank: String(rank) })
	});
	assert.deepEqual(opened, [
		['editor', kept(QW, 2)],
		['comparer', kept(ER, 1)]
	]);
});
