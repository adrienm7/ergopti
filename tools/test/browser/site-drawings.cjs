// tools/test/browser/site-drawings.cjs

/**
 * ==============================================================================
 * MODULE: Site Drawings Checks
 * DESCRIPTION:
 * What a phone must show of the drawn keyboards and of the home page's small
 * drawings. The caller gives how it opens a page (site-new-pages.cjs).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

/** A drawn keyboard is whole on a phone; one to tap keeps finger-wide keys and scrolls. */
async function expectWholeKeyboard(page, open, routes) {
	// The faces: a dead key's hatch is longer than its key and clipped by it.
	const faces = () =>
		page.locator('.board .keyviz-key .keyviz-cap').evaluateAll((nodes) =>
			nodes.map((node) => {
				const { left, right, width } = node.getBoundingClientRect();
				return { left, right, width };
			})
		);
	for (const route of routes) {
		await open(route);
		const drawn = await faces();
		const { width } = page.viewportSize();
		assert.ok(drawn.length > 0, `${route} draws a keyboard`);
		assert.deepEqual(
			drawn.filter((key) => key.left < 0 || key.right > width),
			[],
			`${route} shows every key within the screen`
		);
	}
	await open('/playground');
	const reach = await page.locator('.board.tappable .keyviz-root').evaluate((box) => {
		box.scrollLeft = box.scrollWidth;
		return box.getBoundingClientRect().right;
	});
	const tapped = await faces();
	const left = Math.max(...tapped.map((key) => key.right)) - reach;
	const narrowest = Math.min(...tapped.map((key) => key.width));
	assert.ok(left <= 1, `The keyboard's box scrolls to its last key: ${left} px left`);
	assert.ok(narrowest >= 44, `A key is a finger wide: ${narrowest} px`);
}

/** Every bar of the home page's small drawings has a surface. */
async function expectSketches(page, open) {
	await open('/');
	const bars = await page
		.locator('.sketch [style*="--share"]')
		.evaluateAll((nodes) => nodes.map((node) => node.getBoundingClientRect().width));
	assert.ok(bars.length > 0 && Math.min(...bars) > 1, `The bars are drawn: ${bars.join(', ')} px`);
}

module.exports = { expectSketches, expectWholeKeyboard };
