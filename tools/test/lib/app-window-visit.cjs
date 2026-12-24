// tools/test/lib/app-window-visit.cjs

/**
 * ==============================================================================
 * MODULE: App Window Visit
 * DESCRIPTION:
 * Opens one WebView window of the app, filled by its fixture
 * (tools/test/browser/app-windows-fixtures.cjs), in a browser context of its
 * own: the network refused, the fake host answering, the fixture's data drawn
 * and nothing left busy. The gates that measure a filled window (zoom and
 * reflow, visual geometry) share it, so they see the same window.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { APP_FOLDER, APP_SERVE_ROOT, installFakeHost } = require('./app-window-host.cjs');

const UI = `/${APP_FOLDER}/_shared/ui/`;
const MANIFEST = JSON.parse(
	fs.readFileSync(
		path.join(APP_SERVE_ROOT, APP_FOLDER, '_shared', 'ui', 'apps.manifest.json'),
		'utf8'
	)
);
// The hosted runners need this long to load a page.
const LOAD_TIMEOUT_MS = 30000;

/** The size a window opens at: its manifest entry, or a pane's own size. */
function sizeOf(target) {
	const size = target.size || MANIFEST.apps[target.id];
	assert.ok(size, 'Unknown app window: ' + target.id);
	return { width: size.width, height: size.height };
}

/** The states of a window: the filled window, then each fixture state. */
function statesOf(target) {
	return [{ name: 'filled', enter: null }, ...(target.states || [])];
}

/**
 * Loads a window behind its fake host and waits until its data is drawn.
 * @param {object} page - A new page, its other init scripts already added.
 * @param {string} address - The window's page.
 * @param {object} target - The window's fixture.
 * @param {{locale: string, family?: string}} options - The interface language
 *   and the driver family whose bridge the page finds.
 */
async function fillWindow(page, address, target, { locale, family = 'windows' }) {
	await page.addInitScript(installFakeHost, {
		bridge: target.bridge,
		family,
		locale,
		host: target.host ? target.host.toString() : null
	});
	if (target.seed) await page.addInitScript(target.seed.script, target.seed.arg);
	await page.goto(address);
	if (target.fill) await target.fill(page);
	await page.locator(target.ready).first().waitFor({ state: 'visible' });
	await page.waitForFunction(() => !document.querySelector('[aria-busy="true"]'));
}

/**
 * Opens a filled window, hands its page over and closes it.
 * @param {object} browser - A Playwright browser.
 * @param {string} origin - The origin serving APP_SERVE_ROOT.
 * @param {object} target - The window's fixture.
 * @param {{locale: string, context: object, where: string}} options - The
 *   interface language, the browser context's own settings (viewport, scale)
 *   and the name of the visit in a failure.
 * @param {function(object): Promise<*>} visit - Receives the page.
 * @returns {Promise<*>} What the visit returns; a page error or a native
 *   dialog met on the way fails it.
 */
async function withFilledWindow(
	browser,
	origin,
	target,
	{ locale, context: settings, where },
	visit
) {
	const context = await browser.newContext({ reducedMotion: 'reduce', ...settings });
	try {
		context.setDefaultTimeout(LOAD_TIMEOUT_MS);
		await context.route(
			(url) => !url.href.startsWith(origin + '/'),
			(route) => route.abort()
		);
		const page = await context.newPage();
		const errors = [];
		page.on('pageerror', (error) => errors.push(error.message));
		page.on('dialog', (dialog) => {
			errors.push('native dialog: ' + dialog.message());
			dialog.dismiss().catch(() => {});
		});
		await fillWindow(page, origin + UI + target.id + '/index.html', target, { locale });
		const result = await visit(page);
		assert.deepEqual(errors, [], where + ': page errors');
		return result;
	} finally {
		await context.close();
	}
}

module.exports = { LOAD_TIMEOUT_MS, fillWindow, sizeOf, statesOf, withFilledWindow };
