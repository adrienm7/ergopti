// tools/test/browser/site-text-and-hatching.cjs

/**
 * ==============================================================================
 * MODULE: Site Text Column And Hatching Checks
 * DESCRIPTION:
 * Two things a screenshot shows at once: a text narrower than its window stands
 * in its middle, and a dead key's hatching stays inside the key. Runs inside the
 * phone walk of the site's pages (site-new-pages.cjs).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

/** A text narrower than its window stands in the middle of it, not against its left edge. */
async function expectCenteredText(page, open, viewport) {
	const links = await page.evaluate(() =>
		[...document.querySelectorAll('.foot a')].map((link) => link.pathname)
	);
	const legal = links.find((link) => link.includes('/legal/'));
	await open('/learn');
	const article = await page.locator('.stories a, main a[href*="how-to"]').first();
	await article.click();
	await page.locator('.reading .prose').waitFor();
	await page.setViewportSize({ width: 808, height: viewport.height });
	const sides = () =>
		page.evaluate(() => {
			const { left, right } = document.querySelector('.prose').getBoundingClientRect();
			return { left, right: document.documentElement.clientWidth - right };
		});
	const expectCentered = async (what) => {
		const { left, right } = await sides();
		assert.ok(Math.abs(left - right) < 2 && left > 40, `${what} is centered: ${left} and ${right}`);
	};
	await expectCentered('An article');
	await page.goto(new URL(legal, page.url()).href, { waitUntil: 'networkidle' });
	await expectCentered('A legal page');
	await page.setViewportSize(viewport);
}

/**
 * The chosen layer is cut by its own outlines: with the name of the hidden drawing it takes the
 * place of, its hatching ran over the next keys (2026-12-25).
 */
async function expectOwnHatching(page, open, route) {
	await open(route);
	const shown = page.locator('.layered .chosen .keyviz-dead-hatch').first();
	await page.locator('.layer-choice select').first().selectOption('base');
	await shown.waitFor({ state: 'visible' });
	const twice = await page.evaluate(() => {
		const ids = [...document.querySelectorAll('.layered [id]')].map(({ id }) => id);
		return ids.filter((id, at) => ids.indexOf(id) !== at);
	});
	assert.deepEqual(twice, [], 'No drawing of the figure names a part as another does');
}

module.exports = { expectCenteredText, expectOwnHatching };
