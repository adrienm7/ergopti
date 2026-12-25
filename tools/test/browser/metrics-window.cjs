// tools/test/browser/metrics-window.cjs

/**
 * Opens a metrics dashboard in Chromium with the fake host and its filled
 * fixture, for the browser gates that read what it paints.
 */

'use strict';

const assert = require('node:assert/strict');
const { APP_FOLDER, installFakeHost } = require('../lib/app-window-host.cjs');
const { WINDOWS } = require('./app-windows-fixtures.cjs');

const PAGE_TIMEOUT_MS = 60000;

/**
 * @param {import('playwright').Browser} browser
 * @param {string} origin The loopback server's origin.
 * @param {string} id The dashboard's window id.
 * @param {{colorScheme: string, locale: string, viewport: object}} view
 * @returns {Promise<{context: object, page: object, errors: string[]}>} The
 *     filled page and the errors it throws.
 */
async function openMetricsWindow(browser, origin, id, { colorScheme, locale, viewport }) {
	const target = WINDOWS.find((window) => window.id === id);
	assert.ok(target, `The ${id} fixture is missing`);
	const context = await browser.newContext({ colorScheme, reducedMotion: 'reduce', viewport });
	context.setDefaultTimeout(PAGE_TIMEOUT_MS);
	await context.route(
		(url) => !url.href.startsWith(origin + '/'),
		(route) => route.abort()
	);
	const page = await context.newPage();
	const errors = [];
	page.on('pageerror', (error) => errors.push(error.message));
	await page.addInitScript(installFakeHost, {
		bridge: target.bridge,
		family: 'windows',
		locale,
		host: target.host ? target.host.toString() : null
	});
	await page.goto(`${origin}/${APP_FOLDER}/_shared/ui/${id}/index.html`);
	await target.fill(page);
	await page.locator(target.ready).first().waitFor({ state: 'visible' });
	return { context, page, errors };
}

module.exports = { openMetricsWindow };
