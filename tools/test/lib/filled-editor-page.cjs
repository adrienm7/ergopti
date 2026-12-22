// tools/test/lib/filled-editor-page.cjs

/**
 * ==============================================================================
 * MODULE: Filled Editor Page
 * DESCRIPTION:
 * Opens one editor window over the fake host, filled with its fixture data, for
 * the browser suites that drive it.
 * ==============================================================================
 */

'use strict';

const { installFakeHost } = require('./app-window-host.cjs');

/**
 * Opens the window and waits for its data.
 * @param {import('playwright').Browser} browser
 * @param {string} url - The page's address.
 * @param {Object} target - The window's fixture (app-windows-fixtures).
 * @param {string} family - The host the page runs under: windows, macos or linux.
 * @returns {Promise<{page: import('playwright').Page, errors: string[]}>} The page and its errors.
 */
async function openFilledEditor(browser, url, target, family) {
	const page = await browser.newPage({ viewport: { width: 900, height: 760 } });
	const errors = [];
	page.on('pageerror', (error) => errors.push(error.message));
	await page.addInitScript(installFakeHost, {
		bridge: target.bridge,
		family,
		locale: 'fr',
		host: null
	});
	await page.goto(url);
	await target.fill(page);
	await page.locator(target.ready).first().waitFor();
	return { page, errors };
}

module.exports = { openFilledEditor };
