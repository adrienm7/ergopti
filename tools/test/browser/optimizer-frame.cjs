// tools/test/browser/optimizer-frame.cjs

/**
 * ==============================================================================
 * MODULE: The Optimiser's Frame
 * DESCRIPTION:
 * The browser case of the Optimiser as a tab of the analyser: its answers and
 * the way to the bar's other tabs; its boards once resized; its one launch button. layout-optimizer.playwright.cjs runs it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

/**
 * (optimizer-frame) The Optimiser is a tab of the analyser: each view opens on
 * its answer, computed from the search on screen, and the bar's other tabs lead
 * to the Comparer on the same text and keyboard, whose bar leads back.
 * @param {object} steps - layout-optimizer.playwright.cjs's own: open, showView,
 *   shortBudget, runToEnd and libraryToEnd.
 * @param {import('playwright').Browser} browser
 * @param {string} origin
 */
async function exerciseFrame(steps, browser, origin) {
	const { open, showView, shortBudget, runToEnd, libraryToEnd } = steps;
	const { page, errors, context } = await open(browser, origin);
	const title = () => page.textContent('.answer-title');
	assert.equal(await title(), 'Find a better layout for this text.');
	await page.waitForFunction(() => /\d/.test(document.querySelector('.answer-figure').textContent));
	const empty = [];
	for (const view of ['result', 'others']) {
		await showView(page, view);
		empty.push(await title());
	}
	assert.deepEqual(
		empty,
		Array(2).fill('The answer appears here once a search has run.'),
		'before a run, a view says what brings its answer'
	);
	await showView(page, 'prepare');
	await shortBudget(page);
	assert.match(await runToEnd(page), /^Done/);
	// A run opens its result, and the sentence says the two scores of the tiles.
	assert.equal(await page.isVisible('#lo-result'), true, 'a run opens its result');
	const [start, best] = await page.$$eval('#lo-score dd > output', (outputs) =>
		outputs.map((output) => Number(output.value).toFixed(1))
	);
	assert.equal(await title(), `AZERTY (FR): from ${start}\u00a0to ${best}.`);
	await libraryToEnd(page);
	const existing = await page.textContent('#lo-library-body .lo-library-best .lo-library-name');
	assert.ok((await title()).includes(existing), `the answer names ${existing}: ${await title()}`);
	const widths = await page.$$eval('.answer-drawing rect.mark', (bars) =>
		bars.map((bar) => Number(bar.getAttribute('width')))
	);
	assert.deepEqual(
		widths,
		[...widths].sort((one, other) => other - one),
		'the best layout is the first bar'
	);
	await showView(page, 'swaps');
	await page.click('#lo-swaps-run');
	await page.waitForFunction(() => document.querySelector('#lo-swaps-list li'), null, {
		timeout: 180000
	});
	const swap = await page.$$eval('#lo-swaps-list li:first-child kbd', (keys) =>
		keys.map((key) => key.textContent)
	);
	assert.equal(await title(), `Swapping “${swap[0]}” and “${swap[1]}” helps the most.`);
	// To the Comparer and back, on the text and keyboard in use.
	await showView(page, 'prepare');
	await page.selectOption('#lo-corpus', 'en_wikipedia');
	await page.selectOption('#lo-keyboard', 'ansi');
	await page.click('#lo-group-layout');
	await page.waitForURL('**/layout_analysis/index.html*');
	await page.waitForSelector('#la-results[aria-busy="false"]');
	assert.equal(await page.isVisible('#view_details'), true, 'the tab opens its own view');
	assert.equal(await page.inputValue('#la-corpus'), 'en_wikipedia', 'on the same text');
	assert.equal(await page.inputValue('#la-keyboard'), 'ansi', 'on the same keyboard');
	await page.click('#la-group-optimize');
	await page.waitForURL('**/layout_optimizer/index.html*');
	await page.waitForSelector('#lo-group-optimize[aria-current="page"]');
	assert.equal(await page.inputValue('#lo-corpus'), 'en_wikipedia', 'and back on the same text');
	assert.deepEqual(errors, []);
	await context.close();
}

/**
 * The page opened on its own (the app's own window) and resized: the
 * boards and the chart are redrawn on the next frame, never inside the
 * ResizeObserver, which raised « ResizeObserver loop completed with
 * undelivered notifications » until 2026-11-22.
 */
async function exerciseResize({ open, shortBudget, runToEnd }, browser, origin) {
	const { page, errors, context } = await open(browser, origin);
	await shortBudget(page);
	assert.match(await runToEnd(page), /^Done/);
	const nextFrames = () =>
		page.evaluate(
			() => new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve)))
		);
	const boards = () => page.locator('#lo-result-board svg.keyviz [data-code]').count();
	assert.ok((await boards()) > 0, 'the result board is drawn before the resize');
	for (const width of [1100, 900, 720, 560, 420, 375, 1280]) {
		await page.setViewportSize({ width, height: 900 });
		await nextFrames();
	}
	assert.ok((await boards()) > 0, 'the result board is drawn again after the resize');
	assert.deepEqual(errors, [], 'resizing the page raises no error');
	await context.close();
}

/**
 * The search's one button and where it stands, its line and the cards under it.
 * @returns {Promise<{shown: string[], focused: string, button: object, below: number}>}
 */
const launch = (page) =>
	page.evaluate(() => {
		const buttons = ['lo-run', 'lo-stop', 'lo-retry']
			.map((id) => document.getElementById(id))
			.filter((button) => !button.hidden);
		const { left, right, top } = buttons[0].getBoundingClientRect();
		const block = document.querySelector('.lo-launch');
		return {
			shown: buttons.map((button) => button.id),
			focused: document.activeElement.id,
			button: { middle: (left + right) / 2, top: top + window.scrollY },
			page: document.documentElement.clientWidth / 2,
			height: block.getBoundingClientRect().height
		};
	});

/**
 * (one-launch-button) One button starts, stops and tries again, in the middle
 * of the page: the maintainer found « Stop » disabled beside « Optimize » at
 * the left of an empty line. Its line and its bar keep their room, so nothing
 * moves when a run starts or ends, and the focus follows the button.
 */
async function exerciseLaunch({ open }, browser, origin) {
	const { page, errors, context } = await open(browser, origin);
	await page.evaluate(() => {
		const seconds = document.getElementById('lo-seconds');
		seconds.value = '2';
		seconds.dispatchEvent(new Event('input', { bubbles: true }));
		document.getElementById('lo-iterations').value = '1000000';
		document.getElementById('lo-restarts').value = '1';
	});
	const before = await launch(page);
	assert.deepEqual(before.shown, ['lo-run'], 'one button before a run');
	assert.ok(Math.abs(before.button.middle - before.page) <= 1, 'in the middle of the page');
	assert.equal(await page.textContent('#lo-status'), 'The search takes at most 2 s.');
	await page.focus('#lo-run');
	await page.keyboard.press('Enter');
	await page.waitForSelector('#lo-stop:not([hidden])', { timeout: 120000 });
	const during = await launch(page);
	assert.deepEqual(during.shown, ['lo-stop'], 'one button during a run');
	assert.equal(during.focused, 'lo-stop', 'the focus follows the button');
	assert.ok(Math.abs(during.button.middle - before.button.middle) <= 1, 'at the same place');
	assert.ok(Math.abs(during.height - before.height) <= 1, 'the block keeps its height');
	await page.waitForSelector('#lo-run:not([hidden])', { timeout: 120000 });
	const after = await launch(page);
	assert.deepEqual(after.shown, ['lo-run'], 'one button after a run');
	assert.ok(Math.abs(after.height - before.height) <= 1, 'and nothing moves at its end');
	// One scale: the start and the change add up to the best (it read 93.33, 182.01, +158.35).
	const [start, best, change] = await page.$$eval('#lo-score output', (outputs) =>
		outputs.map((output) => Number(output.value.replace(/[^\d.-]/g, '')))
	);
	assert.ok(Math.abs(start + change - best) <= 0.011, `${start} + ${change} is ${best}`);
	assert.deepEqual(errors, []);
	await context.close();
}

module.exports = {
	launch,
	exerciseLaunch,
	exerciseFrame,
	exerciseResize
};
