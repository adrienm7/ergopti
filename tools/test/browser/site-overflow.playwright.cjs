// tools/test/browser/site-overflow.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Site Overflow
 * DESCRIPTION:
 * No page of the built site scrolls sideways on a narrow phone, with the site's
 * reading settings at their largest (WCAG 1.4.10). The accessibility scan
 * measures the audited routes; this one opens every page, in one engine, so a
 * table or a long word nobody listed is found in minutes.
 *
 * FEATURES & RATIONALE:
 * 1. The window is narrower than the 320 px of WCAG by a margin: a font a hair
 *    wider than the one measured here then still fits.
 * 2. Every page that shows a main part is read from the build, so a new page is
 *    covered the day it is written. A former address only forwards: it is left out.
 * 3. A box that scrolls by itself is no defect: what is refused is the page moving.
 * 4. Two planted pages prove first that an overflow is reported, and that a
 *    table in its own scroller is not.
 *
 * USAGE:  node {tools.test}/browser/site-overflow.playwright.cjs site-directory base-path [--only=/route,…]
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const smoke = require('./site-artifact-smoke.playwright.cjs');
const reading = require('./site-reading.cjs');

const PREFERENCES_KEY = 'ergopti-a11y-preferences';
const NARROWEST = Math.min(...reading.REFLOW_WIDTHS);
const MARGIN = 12;
const VIEWPORT = Object.freeze({ width: NARROWEST - MARGIN, height: 640 });
// Pages open at once: a hosted runner has four cores.
const WORKERS = 4;
const PAGE_TIMEOUT_MS = 30000;
// A page forwards when its head says so, by an instant refresh.
const FORWARD = /<meta\s+http-equiv="refresh"/i;
const SHOWS_CONTENT = /<main[\s>]/i;

/**
 * The addresses of every page of a build, in order.
 * @param {string} site The build's directory.
 * @returns {string[]} Routes without the base path.
 */
function pagesOf(site) {
	return fs
		.readdirSync(site, { recursive: true })
		.filter((file) => file.endsWith('.html'))
		.filter((file) => {
			const html = fs.readFileSync(path.join(site, file), 'utf8');
			return SHOWS_CONTENT.test(html) && !FORWARD.test(html);
		})
		.map(
			(file) =>
				'/' +
				file
					.split(path.sep)
					.join('/')
					.replace(/(?:(^|\/)index)?\.html$/, '')
		)
		.sort();
}

/** What moves the page sideways, by the reading checks' own measure. */
function overflowOf(page) {
	const options = { ...reading.optionsFor('text-' + NARROWEST), checks: ['reflow'] };
	return page.evaluate(reading.measureReading, options).then((found) => found.reflow ?? []);
}

/** An overflow is reported, and a table in its own scroller is not. */
async function proveMeasure(context) {
	const page = await context.newPage();
	const show = (body) =>
		page.setContent(`<!doctype html><html lang="en"><body><main>${body}</main></body></html>`);
	const wide = '<table><tr><td style="min-width: 60rem">Wide</td></tr></table>';
	await show(wide);
	assert.notDeepEqual(await overflowOf(page), [], 'a wide table moves the page');
	await show(`<div style="overflow-x: auto">${wide}</div>`);
	assert.deepEqual(await overflowOf(page), [], 'a table in its own scroller does not');
	await page.close();
}

/** Open every page and gather the ones that move sideways. */
async function measureSite(context, address, routes) {
	const found = [];
	const queue = [...routes];
	const work = async () => {
		const page = await context.newPage();
		for (let route = queue.shift(); route !== undefined; route = queue.shift()) {
			await page.goto(address + route, { waitUntil: 'load', timeout: PAGE_TIMEOUT_MS });
			await page.evaluate(() => document.fonts.ready.then(() => true));
			for (const element of await overflowOf(page)) found.push(`${route}: ${element}`);
		}
		await page.close();
	};
	await Promise.all(Array.from({ length: WORKERS }, work));
	return found.sort();
}

/** Serve a build on loopback while something reads it. */
async function withSite(site, basePath, read) {
	const errors = [];
	const server = http.createServer((request, response) =>
		smoke.serveRequest(site, basePath, request, response, errors)
	);
	await new Promise((resolve, reject) => {
		server.once('error', reject);
		server.listen(0, '127.0.0.1', resolve);
	});
	try {
		return await read('http://127.0.0.1:' + server.address().port);
	} finally {
		server.closeAllConnections();
		await new Promise((resolve) => server.close(resolve));
	}
}

async function main(args = process.argv.slice(2)) {
	const only = args.find((arg) => arg.startsWith('--only='))?.slice('--only='.length);
	const [directory, basePath] = args.filter((arg) => !arg.startsWith('--'));
	assert.ok(
		directory && (basePath === '' || basePath === '/dev'),
		'Expected site-directory base-path'
	);
	const site = path.resolve(directory);
	const routes = pagesOf(site).filter((route) => !only || only.split(',').includes(route));
	assert.ok(routes.length > 0, 'no page to measure');
	await withSite(site, basePath, (origin) =>
		smoke.withBrowser(require('playwright').chromium, async (browser) => {
			const context = await browser.newContext({ serviceWorkers: 'block', viewport: VIEWPORT });
			await context.route('**/*', (route) =>
				new URL(route.request().url()).origin === origin ? route.continue() : route.abort()
			);
			await proveMeasure(context);
			await context.addInitScript(
				([key, value]) => window.localStorage.setItem(key, value),
				[PREFERENCES_KEY, JSON.stringify(reading.READING_MODES.text.preferences)]
			);
			const found = await measureSite(context, origin + basePath, routes);
			assert.deepEqual(
				found,
				[],
				`Pages that scroll sideways at ${VIEWPORT.width} px:\n${found.join('\n')}`
			);
			await context.close();
		})
	);
	console.log(
		`Site overflow: ${routes.length} pages hold in ${VIEWPORT.width} px at the largest text.`
	);
}

if (require.main === module)
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});

module.exports = { pagesOf };
