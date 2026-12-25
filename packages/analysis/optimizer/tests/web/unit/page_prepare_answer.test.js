// packages/analysis/optimizer/tests/web/unit/page_prepare_answer.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Page Prepare Answer Tests
 * DESCRIPTION:
 * The figure that opens « Prepare » is the start's score on the text chosen
 * now: none while there is no text, a new one once a text is read, and one
 * after a run that held the measure back.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { startRun } = require('./support/answered_run.js');
const { TEXT, change, openPage } = require('./support/optimizer_page.js');

// Longer than the pause of a typed text and the start's measure together.
const A_WHILE = 1000;
const figureOf = (page) => {
	const figure = page.root.querySelector('.answer-figure');
	return figure.hidden ? null : figure.querySelector('strong').textContent;
};

test('no figure stays once the reader’s own text is chosen and not given', async () => {
	const page = openPage();
	await page.clock.advance(A_WHILE);
	assert.notEqual(figureOf(page), null);
	change(page.$('lo-corpus'), 'custom');
	await page.clock.advance(A_WHILE);
	assert.equal(figureOf(page), null);
});

test('a text typed or opened is scored, and one that goes takes its figure away', async () => {
	const page = openPage();
	change(page.$('lo-corpus'), 'custom');
	change(page.$('lo-text'), TEXT);
	await page.clock.advance(A_WHILE);
	assert.notEqual(figureOf(page), null);

	const open = async (name, text) => {
		page.$('lo-file').files = [{ name, size: text.length, text: async () => text }];
		page.$('lo-file').dispatchEvent({ type: 'change', bubbles: true });
		await page.clock.advance(A_WHILE);
	};
	const first = figureOf(page);
	await open('other.txt', 'zoo wax jazz kiwi quiz exam whisky yak '.repeat(8));
	assert.notEqual(figureOf(page), null);
	assert.notEqual(figureOf(page), first);
	await open('photo.jpg', 'x');
	assert.equal(figureOf(page), null);
});

test('a run begun before the start was scored leaves it scored when it ends', async () => {
	for (const end of ['done', 'fail']) {
		const page = openPage({ workers: true, threads: 2 });
		page.$('lo-run').click();
		await page.clock.advance(0);
		page.workers[0].onmessage({ data: { type: 'error', code: '', message: 'over' } });
		await page.clock.advance(A_WHILE);
		page.$('lo-step-prepare').click();
		assert.notEqual(figureOf(page), null, 'after a failure');

		await startRun(page);
		change(page.$('lo-start'), 'colemak');
		await page.clock.advance(A_WHILE);
		page[end](110);
		await page.clock.advance(A_WHILE);
		page.$('lo-step-prepare').click();
		assert.match(page.root.querySelector('.answer-figure').textContent, /Colemak/, end);
	}
});

test('a start already scored is not scored again when a run ends', async () => {
	const page = openPage({ workers: true, threads: 2 });
	await startRun(page);
	const { analyse } = page.E;
	const analysed = [];
	page.E.analyse = (layout, ...rest) => {
		analysed.push(layout.name);
		return analyse(layout, ...rest);
	};
	page.fail();
	await page.clock.advance(A_WHILE);
	assert.deepEqual(analysed, []);
	page.$('lo-step-prepare').click();
	assert.notEqual(figureOf(page), null);
});
