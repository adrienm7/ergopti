// tools/test/browser/library-on-demand.cjs

/**
 * ==============================================================================
 * MODULE: Library Layouts Loaded on Demand
 * DESCRIPTION:
 * Opens « Essayer » and the typing trainer in the form the site publishes
 * (tools/build/site-layout-library.cjs): most layouts named only. Run by
 * studio-try.playwright.cjs, on its server.
 *
 * WHAT IT PROVES, on both pages:
 * 1. the default layout works without the library's keys being loaded;
 * 2. a layout chosen is said to load, then types its own keys, and an address
 *    that names one opens on it;
 * 3. when the keys cannot be loaded the page says so, keeps the layout it had,
 *    and the next choice tries again.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../../lib/paths.cjs');
const { FOLDER, LAYOUTS, layoutLibrary } = require('../../build/site-layout-library.cjs');

const KEY = 'KeyQ';
const PAGES = [
	{
		page: 'layout_try',
		select: '#lt-layout',
		title: '#lt-board-title',
		error: '#lt-layout-error',
		ready: '#input-text[data-emulation-state="ready"]:not(:disabled)',
		loading: () => document.getElementById('lt-status').textContent === 'Loading…'
	},
	{
		page: 'ergotype',
		select: '#tr-layout',
		title: '#tr-board-title',
		error: '#tr-error',
		ready: '[data-train-state="ready"]:not(:disabled)',
		loading: () => Boolean(document.querySelector('[data-train-state="loading"][aria-busy="true"]'))
	}
];

const published = layoutLibrary((page) =>
	fs.readFileSync(shared('ui', page, 'index.html'), 'utf8')
);

/** A library layout that types one letter on KEY, another than Ergopti's. */
function pickedLayout() {
	const context = vm.createContext({});
	vm.runInContext(fs.readFileSync(shared(FOLDER, 'analysis_data.js'), 'utf8'), context);
	return context.LAYOUT_ANALYSIS_DATA.layouts.find(
		(layout) => layout.origin === 'library' && !layout.geometry && layout.rows[KEY]?.[0] === 'q'
	);
}

/** Opens a page as published; `answer` serves the library's script. */
async function openPublished(browser, origin, target, query, answer) {
	const context = await browser.newContext({ viewport: { width: 1100, height: 900 } });
	const page = await context.newPage();
	const seen = { library: 0, whole: 0, errors: [] };
	page.on('pageerror', (error) => seen.errors.push(error.message));
	await page.route('**/ui/**', (route) => {
		const file = new URL(route.request().url()).pathname.slice(1);
		if (file === `${FOLDER}/analysis_data.js`) seen.whole++;
		if (!published.has(file)) return route.continue();
		const contentType = file.endsWith('.html') ? 'text/html' : 'text/javascript; charset=utf-8';
		const reply = () => route.fulfill({ body: published.get(file), contentType });
		if (file !== `${FOLDER}/${LAYOUTS}`) return reply();
		seen.library++;
		return answer(route, reply);
	});
	await page.goto(`${origin}/ui/${target.page}/index.html${query}`);
	await page.locator(target.ready).waitFor();
	return { context, page, seen };
}

async function exerciseChoice(browser, origin, target, picked) {
	let release;
	const held = new Promise((resolve) => (release = resolve));
	const { context, page, seen } = await openPublished(
		browser,
		origin,
		target,
		'?lang=en',
		(_, reply) => held.then(reply)
	);
	assert.equal(seen.library, 0, `${target.page}: Ergopti needs no library`);
	assert.match(await page.textContent(target.title), /Ergopti/);
	await page.selectOption(target.select, picked.id);
	await page.waitForFunction(target.loading);
	assert.equal(await page.inputValue(target.select), picked.id);
	release();
	await page.waitForFunction(
		([title, name]) => document.querySelector(title).textContent.includes(name),
		[target.title, picked.name]
	);
	await page.locator(target.ready).waitFor();
	if (target.page === 'layout_try') {
		await page.focus('#input-text');
		await page.keyboard.press(KEY);
		assert.equal(await page.inputValue('#input-text'), picked.rows[KEY][0]);
		assert.equal(await page.textContent('#lt-status'), '');
	}
	assert.equal(seen.library, 1, `${target.page}: one load for the whole library`);
	assert.equal(seen.whole, 0, `${target.page}: the whole data is not loaded`);
	assert.deepEqual(seen.errors, []);
	await context.close();
}

async function exerciseAddress(browser, origin, target, picked) {
	const query = `?lang=en&layout=${picked.id}`;
	const { context, page, seen } = await openPublished(browser, origin, target, query, (_, reply) =>
		reply()
	);
	await page.waitForFunction(
		([title, name]) => document.querySelector(title).textContent.includes(name),
		[target.title, picked.name]
	);
	assert.equal(await page.inputValue(target.select), picked.id);
	assert.deepEqual(seen.errors, []);
	await context.close();
}

async function exerciseFailure(browser, origin, target, picked) {
	let online = false;
	const { context, page, seen } = await openPublished(
		browser,
		origin,
		target,
		'?lang=en',
		(route, reply) => (online ? reply() : route.abort())
	);
	await page.selectOption(target.select, picked.id);
	const error = page.locator(target.error);
	await error.waitFor();
	assert.ok((await error.textContent()).includes(picked.name), `${target.page}: names the layout`);
	await page.locator(target.ready).waitFor();
	assert.equal(await page.inputValue(target.select), 'ergopti', `${target.page}: keeps its layout`);
	assert.match(await page.textContent(target.title), /Ergopti/);
	online = true;
	await page.selectOption(target.select, picked.id);
	await page.waitForFunction(
		([title, name]) => document.querySelector(title).textContent.includes(name),
		[target.title, picked.name]
	);
	await error.waitFor({ state: 'hidden' });
	assert.deepEqual(seen.errors, []);
	await context.close();
}

/**
 * Runs every case on both pages.
 * @param {import('playwright').Browser} browser
 * @param {string} origin - The server of the shared tree.
 */
async function exerciseLibraryOnDemand(browser, origin) {
	const picked = pickedLayout();
	assert.ok(picked, `no library layout types a letter on ${KEY}`);
	for (const target of PAGES) {
		await exerciseChoice(browser, origin, target, picked);
		await exerciseAddress(browser, origin, target, picked);
		await exerciseFailure(browser, origin, target, picked);
	}
}

module.exports = { exerciseLibraryOnDemand };
