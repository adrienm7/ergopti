// tools/test/browser/site-preferences.cjs

/**
 * ==============================================================================
 * MODULE: Site Preferences Checks
 * DESCRIPTION:
 * What a visitor sets on the new pages and finds again on the next one: the
 * theme of the footer and the reading settings of the header, whose fields are
 * those a11y_prefs.js knows. Also the anchors of the former one-page site, and
 * the visit counter, driven here with an endpoint of our own because the site
 * has no code yet. site-structure.playwright.cjs runs these.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const products = require('../../lib/products.cjs');

const LAYOUT_ROUTE = `/${products.name('layout', 'route')}`;
const FORMER_ANCHOR = 'keyboard_frequences';
const FORMER_SECTIONS = `${LAYOUT_ROUTE}/presentation`;
const COUNTER = 'https://counter.invalid/count';
/** Long enough for an idle page to have sent a visit it should not send. */
const QUIET_MS = 1500;

const look = (page) =>
	page.evaluate(() => ({
		theme: document.documentElement.dataset.theme,
		chosen: document.querySelector('.themes :checked').value,
		text: document.documentElement.dataset.a11yText,
		size: parseFloat(getComputedStyle(document.documentElement).fontSize)
	}));

/** The theme chosen in the footer holds on the next page, and « System » forgets it. */
async function exerciseTheme(page, address) {
	await page.goto(address('/'), { waitUntil: 'networkidle' });
	await page.locator('.themes [value=dark]').check();
	await page.goto(address(LAYOUT_ROUTE), { waitUntil: 'networkidle' });
	const kept = await look(page);
	assert.deepEqual([kept.theme, kept.chosen], ['dark', 'dark'], 'The theme is kept');
	await page.locator('.themes [value=system]').check();
	await page.reload({ waitUntil: 'networkidle' });
	const back = await look(page);
	assert.deepEqual([back.theme, back.chosen], [undefined, 'system'], '« System » is kept too');
}

/** The dialog offers exactly the owner's settings, applies one, keeps it and resets it. */
async function exerciseReadingSettings(page, address) {
	const open = async () => {
		await page.locator('.settings-button').click();
		await page.locator('.settings[open]').waitFor();
		await page.waitForFunction(() => window.ErgoptiA11yPrefs !== undefined);
	};
	await open();
	const { offered, known } = await page.evaluate(() => {
		const values = (field) =>
			field.options ? [...field.options].map((option) => option.value) : [field.value];
		const fields = [...document.querySelectorAll('.settings [name]')];
		const { PREFERENCES } = window.ErgoptiA11yPrefs;
		return {
			offered: Object.fromEntries(fields.map((field) => [field.name, values(field)])),
			known: Object.fromEntries(
				Object.entries(PREFERENCES).map(([name, { values }]) => [
					name,
					values.length > 2 ? values : values.slice(1)
				])
			)
		};
	});
	assert.deepEqual(offered, known, 'The dialog offers the settings a11y_prefs.js knows');

	const { size } = await look(page);
	await page.locator('.settings [name=text]').selectOption('150');
	await page.waitForFunction(() => document.documentElement.dataset.a11yText === '150');
	await page.locator('.settings [type=submit]').click();
	await page.goto(address('/'), { waitUntil: 'networkidle' });
	assert.equal((await look(page)).size, size * 1.5, 'The text size holds on the next page');
	await open();
	assert.equal(await page.locator('.settings [name=text]').inputValue(), '150');
	await page.locator('.settings [type=reset]').click();
	await page.waitForFunction(() => document.documentElement.dataset.a11yText === undefined);
	await page.keyboard.press('Escape');
	assert.equal(
		await page.evaluate(() => document.activeElement.matches('.settings-button')),
		true,
		'The closed dialog gives the focus back'
	);
}

/** An anchor of the former one-page site leads to the page that holds it now. */
async function exerciseFormerAnchor(page, address) {
	await page.goto('about:blank');
	await page.goto(`${address('/')}#${FORMER_ANCHOR}`);
	await page.waitForURL(`**${FORMER_SECTIONS}*#${FORMER_ANCHOR}`);
	// Left while it loads, the page would report its own requests as failed.
	await page.waitForLoadState('networkidle');
	await page.locator(`#${FORMER_ANCHOR}`).waitFor({ state: 'attached' });
}

/** The counter sends one visit, without a cookie, and none for a driven browser. */
async function exerciseCounter(page, address) {
	const visits = [];
	await page.route(`${COUNTER}*`, (route) => {
		visits.push(new URL(route.request().url()).searchParams);
		return route.fulfill({ status: 200, body: '' });
	});
	const start = () =>
		page.evaluate(
			([src, endpoint]) => {
				const script = document.createElement('script');
				Object.assign(script, { type: 'module', src });
				script.dataset.endpoint = endpoint;
				document.body.append(script);
			},
			[address('/js/statistics.js'), COUNTER]
		);
	await page.goto(address(LAYOUT_ROUTE), { waitUntil: 'networkidle' });
	assert.equal(await page.locator('script[data-endpoint]').count(), 0, 'No code, no counter');
	await page.evaluate(() =>
		Object.defineProperty(navigator, 'webdriver', { configurable: true, value: true })
	);
	await start();
	await page.waitForTimeout(QUIET_MS);
	assert.deepEqual(visits, [], 'A driven browser is not a visit');

	await page.goto(address(LAYOUT_ROUTE), { waitUntil: 'networkidle' });
	await page.evaluate(() =>
		Object.defineProperty(navigator, 'webdriver', { configurable: true, value: false })
	);
	const sent = page.waitForRequest((request) => request.url().startsWith(COUNTER));
	await start();
	assert.equal((await (await sent).allHeaders()).cookie, undefined, 'No cookie is sent');
	assert.deepEqual([...visits[0].keys()], ['p', 't'], 'Only the page is told');
	assert.equal(visits[0].get('p'), new URL(address(LAYOUT_ROUTE)).pathname);
	await page.unroute(`${COUNTER}*`);
}

/** Every preference check, on one page that keeps its storage from step to step. */
async function exercisePreferences(page, origin, basePath) {
	const address = (route) => origin + basePath + route;
	await exerciseTheme(page, address);
	await exerciseReadingSettings(page, address);
	await exerciseFormerAnchor(page, address);
	await exerciseCounter(page, address);
}

module.exports = { exercisePreferences };
