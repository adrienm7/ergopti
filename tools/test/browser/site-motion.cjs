// tools/test/browser/site-motion.cjs

/**
 * ==============================================================================
 * MODULE: Site Motion Checks
 * DESCRIPTION:
 * The entrances of the new pages: a block below the first screen rises once
 * when it enters the window and ends as the stylesheet draws it, nothing is
 * hidden before, the first screen does not move, and a visitor who asks for
 * less motion, in the system or in the reading settings, gets none, nor a colour
 * that follows late.
 * site-structure.playwright.cjs runs these.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { rel } = require('#paths');
const { assertInstantColours } = require('../lib/reduced-motion.cjs');

/** Where a11y_prefs.js keeps the reading settings. */
const READING_KEY = 'ergopti-a11y-preferences';

const BLOCK = '.tools .card';
/** Longer than a whole group takes to enter. */
const SETTLED_MS = 1200;

/** Count every animation a page starts. */
function countAnimations() {
	window.started = 0;
	const { animate } = Element.prototype;
	Element.prototype.animate = function (...rest) {
		window.started++;
		return animate.apply(this, rest);
	};
}

const started = (page) => page.evaluate(() => window.started);

/** A visitor's page on the home page, once idle. */
async function open(context, address, { reduced = false, setting = false } = {}) {
	const page = await context.newPage();
	await page.addInitScript(countAnimations);
	if (setting)
		await page.addInitScript(
			(key) => localStorage.setItem(key, JSON.stringify({ motion: 'reduce' })),
			READING_KEY
		);
	await page.emulateMedia({ reducedMotion: reduced ? 'reduce' : 'no-preference' });
	await page.goto(address, { waitUntil: 'networkidle' });
	return page;
}

/** Scroll to the blocks and wait until their entrance is over. */
async function meet(page) {
	await page.locator(BLOCK).first().scrollIntoViewIfNeeded();
	await page.waitForTimeout(SETTLED_MS);
	return page.locator(BLOCK).evaluateAll((blocks) =>
		blocks.map((block) => {
			const { opacity, translate } = getComputedStyle(block);
			return `${opacity} ${translate}`;
		})
	);
}

async function exerciseMotion(page, origin, basePath) {
	const address = `${origin}${basePath}/`;
	const context = await page.context().browser().newContext({ serviceWorkers: 'block' });
	try {
		await assertInstantColours(context.browser(), rel('site', 'lib', 'css', 'accessibility.css'));
		const visitor = await open(context, address);
		assert.equal(await started(visitor), 0, 'The first screen does not move');
		assert.equal(
			await visitor
				.locator(BLOCK)
				.last()
				.evaluate((block) => getComputedStyle(block).opacity),
			'1',
			'A block that waits is not hidden'
		);
		assert.deepEqual([...new Set(await meet(visitor))], ['1 none'], 'An entrance ends in place');
		const met = await started(visitor);
		assert.ok(met > 0, 'The blocks enter');
		await visitor.evaluate(() => scrollTo(0, 0));
		await visitor.waitForTimeout(SETTLED_MS);
		await meet(visitor);
		assert.equal(await started(visitor), met, 'A block enters once');
		await visitor.close();

		for (const refusal of [{ reduced: true }, { setting: true }]) {
			const still = await open(context, address, refusal);
			await meet(still);
			assert.equal(await started(still), 0, `No motion with ${Object.keys(refusal)[0]}`);
			await still.close();
		}
	} finally {
		await context.close();
	}
}

module.exports = { exerciseMotion };
