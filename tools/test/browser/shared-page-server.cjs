// tools/test/browser/shared-page-server.cjs

/**
 * ==============================================================================
 * MODULE: Shared Page Server
 * DESCRIPTION:
 * What the browser tests of one shared page have in common: the shared pages on
 * a local port, the English catalogue as the drivers fill it, and the text of an
 * element as it is read.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const { chromium } = require('playwright');
const { shared } = require('../../lib/paths.cjs');
const { fillCatalogue } = require('../../lib/product/products.cjs');

const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css' };
const LOCALES = shared('core', 'i18n', 'data', 'locales');

/** The English texts, product names filled in. */
const englishStrings = () =>
	fillCatalogue(JSON.parse(fs.readFileSync(path.join(LOCALES, 'en.json'), 'utf8')));

/** Serves the shared pages, and nothing outside their folder. */
function serve() {
	const root = shared('ui');
	const server = http.createServer((request, response) => {
		const file = path.join(root, decodeURIComponent(new URL(request.url, 'http://x').pathname));
		if (!file.startsWith(root + path.sep) || !fs.existsSync(file) || !fs.statSync(file).isFile()) {
			response.writeHead(404).end();
			return;
		}
		response.writeHead(200, { 'content-type': TYPES[path.extname(file)] || 'text/plain' });
		response.end(fs.readFileSync(file));
	});
	return new Promise((resolve) => server.listen(0, '127.0.0.1', () => resolve(server)));
}

/** An element's text, its spaces collapsed. */
const text = (page, selector) =>
	page.locator(selector).evaluate((node) => node.textContent.replace(/\s+/g, ' ').trim());

/**
 * Opens a window's page with its fixture's host (app-windows-fixtures.cjs), the
 * messages it posts recorded in window.messages and the fixture's state in
 * window.lastState.
 * @returns {Promise<{page: object, failures: string[], last: () => Promise<any>}>}
 */
async function openWindow(browser, port, fixture) {
	const page = await browser.newPage();
	const failures = [];
	page.on('pageerror', (error) => failures.push(error.message));
	await page.addInitScript(
		({ words, host, bridge }) => {
			window._i18n_strings = words;
			window._i18n_locale = 'en';
			window.messages = [];
			const answer = new Function('return ' + host)();
			const postMessage = (message) => {
				window.messages.push(JSON.parse(JSON.stringify(message)));
				answer(message);
			};
			window.webkit = { messageHandlers: { [bridge]: { postMessage } } };
		},
		{ words: englishStrings(), host: fixture.host.toString(), bridge: fixture.bridge }
	);
	await page.goto(`http://127.0.0.1:${port}/${fixture.id}/index.html`);
	await page.waitForSelector(fixture.ready);
	await page.evaluate((state) => {
		window.lastState = state;
	}, fixture.state);
	return { page, failures, last: () => page.evaluate(() => window.messages.at(-1)) };
}

/**
 * Runs each case on a window of its own and ends the process with the verdict.
 * @param {object} fixture
 * @param {[string, (opened: object) => Promise<void>][]} cases
 */
async function runWindowCases(fixture, cases) {
	const server = await serve();
	const browser = await chromium.launch();
	try {
		for (const [name, run] of cases) {
			const opened = await openWindow(browser, server.address().port, fixture);
			await run(opened);
			assert.deepEqual(opened.failures, [], name);
			await opened.page.close();
			console.log(`[OK] ${name}`);
		}
	} catch (error) {
		console.error(error);
		process.exitCode = 1;
	} finally {
		await browser.close();
		server.close();
	}
}

module.exports = { englishStrings, runWindowCases, serve, text };
