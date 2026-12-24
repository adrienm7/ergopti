// tools/test/browser/studio-large-text.cjs

/**
 * ==============================================================================
 * MODULE: Studio Large Text Browser Case
 * DESCRIPTION:
 * The Comparer on a tablet, driven in Chromium by layout-editor.playwright.cjs
 * on its loopback server: with the text doubled nothing leaves the page and the
 * answer keeps its lines; at any size a metric's title ends with its numbers.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openView } = require('./comparer-frame.cjs');

/**
 * (large-text-fits, numbers-under-titles) A 200 % text halves the room and not
 * the window, so no media query sees it: on a tablet two tabs left the page and
 * the answer's title stood one letter per line. And a metric's title ends where
 * its numbers end: its « i » once stood between the two.
 */
async function exerciseLargeText(browser, origin) {
	const context = await browser.newContext({ viewport: { width: 768, height: 900 } });
	const page = await context.newPage();
	await page.goto(
		`${origin}/ui/layout_analysis/index.html?lang=fr&layouts=ergopti,azerty,bepo,qwerty`
	);
	await page.locator('#la-results[aria-busy="false"]').waitFor({ state: 'attached' });
	await openView(page, 'table');
	const gaps = await page.evaluate(() => {
		const row = document.querySelector('#la-table tbody tr');
		const end = (node) => {
			const range = document.createRange();
			range.selectNodeContents(node);
			return range.getBoundingClientRect().right;
		};
		return Array.from(document.querySelectorAll('#la-table thead th.la-th-metric'), (th) =>
			Math.abs(end(th.querySelector('.la-sort')) - end(row.cells[th.cellIndex]))
		);
	});
	assert.ok(gaps.length > 0 && gaps.every((gap) => gap <= 2), `titles end off: ${gaps}`);
	await page.evaluate(() => {
		document.documentElement.dataset.a11yText = '200';
		window.dispatchEvent(new Event('resize'));
	});
	// An open explanation follows its page: it once stayed past the right edge.
	await page.locator('#la-table thead .la-info').first().click();
	await page.setViewportSize({ width: 390, height: 900 });
	await page.evaluate(() => new Promise((done) => requestAnimationFrame(() => setTimeout(done))));
	const popover = await page.evaluate(() => {
		const box = document.querySelector('#la-popover').getBoundingClientRect();
		return { left: box.left, over: box.right - document.documentElement.clientWidth };
	});
	assert.ok(popover.left >= 0 && popover.over <= 0, `popover: ${JSON.stringify(popover)}`);
	await page.keyboard.press('Escape');
	await page.setViewportSize({ width: 768, height: 900 });
	await openView(page, 'overview');
	const large = await page.evaluate(() => ({
		page: document.documentElement.scrollWidth - document.documentElement.clientWidth,
		title:
			document.querySelector('#answer_title').clientWidth /
			document.querySelector('.answer').clientWidth
	}));
	assert.ok(large.page <= 0, `a large text widens the page by ${large.page} px`);
	assert.ok(large.title > 0.5, `the answer's title keeps ${large.title} of its block`);
	await context.close();
}

module.exports = { exerciseLargeText };
