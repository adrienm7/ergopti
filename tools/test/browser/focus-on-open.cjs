// tools/test/browser/focus-on-open.cjs

/**
 * ==============================================================================
 * MODULE: Focus On Open
 * DESCRIPTION:
 * Where the keyboard is once a page is loaded. Nothing takes the focus on a
 * page: a frame that focused its own field pulled the reader down the page
 * (WCAG 2.4.3, 3.2.1). The typing trainer is the one exception (maintainer,
 * 2026-12-22): its field takes the focus once the page is loaded, and only if
 * the visitor has not moved it. keyboard-operability.playwright.cjs runs this.
 * ==============================================================================
 */

'use strict';

const products = require('../../lib/product/products.cjs');

const TRAINER_ROUTE = `/lab/${products.name('trainer', 'route')}`;
/** The trainer's page in each language. */
const isTrainer = (route) => [TRAINER_ROUTE, `/fr${TRAINER_ROUTE}`].includes(route);
const TRAINER_FIELD = '#tr-input';
const TRAINER_FRAME = '**/ergotype/index.html*';
/** The visitor's own stop, before the trainer is there. */
const VISITOR_STOP = '.skip';
/** Longer than the trainer takes to be ready. */
const READY_TIMEOUT_MS = 60000;

/** The focused element, looked up through the frames, as a selector. */
function focusedElement(page) {
	return page.evaluate(() => {
		let active = document.activeElement;
		while (active?.contentDocument) active = active.contentDocument.activeElement;
		if (!active || active === active.ownerDocument.body) return null;
		return active.id ? '#' + active.id : active.tagName.toLowerCase() + '.' + active.className;
	});
}

/** Give the focus back to the top of the page, where a reader starts. */
function releaseFocus(page) {
	return page.evaluate(() => {
		document.activeElement.blur();
		getSelection().collapse(document.body, 0);
	});
}

/**
 * The problems of a loaded page's focus; the focus is then at its top.
 * @param {object} page The page, loaded and settled.
 * @param {string} route Its route.
 * @returns {Promise<string[]>}
 */
async function focusProblems(page, route) {
	const wanted = isTrainer(route) ? TRAINER_FIELD : null;
	const focused = await focusedElement(page);
	if (focused !== null) await releaseFocus(page);
	if (focused === wanted) return [];
	return [
		wanted
			? `the loaded page has the focus on ${focused}, not on ${wanted}`
			: `the page moves the focus to ${focused} while it loads`
	];
}

/**
 * The visitor is already somewhere when the trainer gets ready: they stay there.
 * @param {object} context The browser context.
 * @param {string} address The site's address, base path included.
 * @returns {Promise<string[]>}
 */
async function visitorKeepsFocus(context, address) {
	const page = await context.newPage();
	let release;
	const moved = new Promise((resolve) => (release = resolve));
	try {
		await page.route(TRAINER_FRAME, async (route) => {
			await moved;
			await route.fallback();
		});
		await page.goto(address + TRAINER_ROUTE, { waitUntil: 'commit' });
		await page.locator(VISITOR_STOP).focus();
		release();
		await page
			.frameLocator(`iframe[src*="/ergotype/"]`)
			.locator(`${TRAINER_FIELD}:not([disabled])`)
			.waitFor({ timeout: READY_TIMEOUT_MS });
		await page.waitForLoadState('load');
		const kept = await page.evaluate((stop) => document.activeElement.matches(stop), VISITOR_STOP);
		return kept ? [] : ['the trainer takes the focus from the visitor who had moved it'];
	} finally {
		release();
		await page.close();
	}
}

module.exports = { TRAINER_ROUTE, focusProblems, visitorKeepsFocus };
