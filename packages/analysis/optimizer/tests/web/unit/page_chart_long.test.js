// packages/analysis/optimizer/tests/web/unit/page_chart_long.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Page Long Chart Tests
 * DESCRIPTION:
 * Holds what the progress chart of a long run keeps: every point up to 240,
 * then the first, the last and every other one between. Apart from
 * page_chart.test.js because each of its reports redraws the whole chart.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { openPage } = require('../support/optimizer_page.js');

const LIMIT = 240;

const upTo = (last) => Array.from({ length: last }, (_, i) => i + 1);

test('a long run keeps its first and last points and every other one between', async () => {
	const page = openPage({ workers: true, threads: 2, library: ['azerty', 'qwerty'] });
	// The plot spans 600 px, from x = 64.
	page.document.boxWidth = 684;
	page.$('lo-run').click();
	await page.clock.advance(0);
	const [worker] = page.workers;
	/** A second later, the same best again: one more point. */
	const hold = async () => {
		await page.clock.advance(1000);
		const progress = {
			restart: 0,
			iteration: 1,
			evaluations: 10,
			best: -100,
			bestEngine: -100,
			startScore: -100
		};
		worker.onmessage({ data: { type: 'progress', progress, layout: null, change: null } });
	};
	/** The seconds of the points on the line, read from their x. */
	const seconds = (last) =>
		Array.from(
			page
				.$('lo-chart-svg')
				.querySelector('.lo-chart-line')
				.getAttribute('d')
				.matchAll(/H ([\d.]+)/g),
			([, x]) => Math.round(((Number(x) - 64) / 600) * last)
		);
	for (let i = 0; i < LIMIT; i++) await hold();
	assert.deepEqual(seconds(LIMIT), upTo(LIMIT));
	await hold();
	const even = upTo(LIMIT).filter((second) => second % 2 === 0);
	assert.deepEqual(seconds(LIMIT + 1), [1, ...even, LIMIT + 1]);
});
