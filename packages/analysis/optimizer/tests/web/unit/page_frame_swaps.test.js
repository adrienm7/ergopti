// packages/analysis/optimizer/tests/web/unit/page_frame_swaps.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Page Small Swaps Tests
 * DESCRIPTION:
 * Holds what the page gives its small swaps and does with them: they are looked
 * for on the start, or on the result once a run has ended, on the text and the
 * board chosen; the best is the view's answer, one applied opens the Editor,
 * and another start drops them all.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { change, openPage, plain, said } = require('../support/optimizer_page.js');

const open = (options) =>
	openPage({ workers: true, threads: 2, library: ['azerty', 'qwerty'], ...options });

/** The answer of the view on screen: its title, its figure and what the figure is of. */
function answer({ root }) {
	const figure = root.querySelector('.answer-figure');
	return [
		root.querySelector('.answer-title').textContent,
		figure.hidden ? null : figure.querySelector('strong').textContent,
		figure.hidden ? null : figure.querySelector('small').textContent
	];
}

/** Starts a run whose worker the test answers for; its start layout. */
async function run(page) {
	page.$('lo-run').click();
	await page.clock.advance(0);
	const worker = page.workers.at(-1);
	const { start } = worker.sent[0].request;
	const change = { share: 0, count: 0, units: [] };
	page.done = (layout) =>
		worker.onmessage({
			data: {
				type: 'done',
				result: {
					method: page.O.DEFAULT_METHOD,
					score: -100,
					searchScore: -100,
					engineScore: -100,
					restart: 0,
					evaluations: 20,
					layout,
					change
				}
			}
		});
	return plain(start);
}

/** Keeps what the page gives the small swaps: their layout, and what is done with them. */
function openWithSwaps(options) {
	let given;
	const page = open({
		...options,
		before: (window) => {
			const { mount } = window.LAYOUT_ANALYSIS_SWAPS;
			window.LAYOUT_ANALYSIS_SWAPS.mount = (box, swaps) => {
				given = swaps;
				return mount(box, swaps);
			};
		}
	});
	page.swaps = given;
	return page;
}
const swapsStatus = ({ root }) => root.querySelector('.la-swaps-status').textContent;

test('the small swaps of the start are searched, told as the answer and applied', async () => {
	const sent = [];
	const page = open({ host: { openEditor: (layout) => sent.push(plain(layout)) } });
	page.$('lo-step-swaps').click();
	assert.deepEqual(answer(page), [said('layout_optimizer.answer.swaps'), null, null]);
	page.$('lo-swaps-run').click();
	await page.clock.advance(10);
	const [first] = page.$('lo-swaps-list').children;
	const [a, b] = first.querySelectorAll('kbd').map((key) => key.textContent);
	const gain = /\+[\d.]+/.exec(first.querySelector('.la-swap-gain').textContent)[0];
	assert.deepEqual(answer(page), [
		said('layout_optimizer.answer.swap', { a, b }),
		gain,
		said('layout_analysis.unit.points')
	]);
	const apply = first.querySelector('.la-swap-apply');
	const [from, to] = apply.dataset.codes.split(' ');
	apply.click();
	const start = plain(page.E.libraryLayouts().find((layout) => layout.id === 'azerty'));
	assert.equal(sent.length, 1);
	assert.equal(sent[0].id, 'azerty');
	assert.equal(sent[0].rows[from][0], start.rows[to][0]);
	assert.equal(sent[0].rows[to][0], start.rows[from][0]);
});

test('the swaps are ranked on the text and the board chosen', async () => {
	const page = openWithSwaps();
	change(page.$('lo-keyboard'), 'ansi');
	const context = await page.swaps.context();
	assert.deepEqual(Object.keys(context).sort(), ['analysis', 'layout', 'tables']);
	assert.equal(context.layout.id, 'azerty');
	assert.equal(context.analysis.keyboard, 'ansi');
	assert.equal(context.tables, page.window.LAYOUT_ANALYSIS_CORPORA[page.$('lo-corpus').value]);
});

test('once a run has ended its result has the swaps, not the start', async () => {
	const sent = [];
	const page = openWithSwaps({ host: { openEditor: (layout) => sent.push(plain(layout)) } });
	const start = await run(page);
	assert.equal((await page.swaps.context()).layout.id, 'azerty');
	page.done({ ...start, id: 'azerty_optimized' });
	assert.equal((await page.swaps.context()).layout.id, 'azerty_optimized');
	page.swaps.onApply(['KeyQ', 'KeyW']);
	assert.equal(sent[0].id, 'azerty_optimized');
	assert.equal(sent[0].rows.KeyQ[0], start.rows.KeyW[0]);
});

test('another start drops the swaps found and the search under way', () => {
	const page = openWithSwaps();
	page.$('lo-step-swaps').click();
	page.$('lo-swaps-run').click();
	page.swaps.onFound({ swaps: [{ keys: ['e', 'k'], gain: 2 }], total: 5 });
	assert.equal(answer(page)[0], said('layout_optimizer.answer.swap', { a: 'e', b: 'k' }));
	change(page.$('lo-start'), 'qwerty');
	assert.equal(swapsStatus(page), said('layout_analysis.swaps.stale'));
	page.$('lo-step-prepare').click();
	page.$('lo-step-swaps').click();
	assert.equal(answer(page)[0], said('layout_optimizer.answer.swaps'));
});
