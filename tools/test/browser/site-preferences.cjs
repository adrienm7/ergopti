// tools/test/browser/site-preferences.cjs

/**
 * ==============================================================================
 * MODULE: Site Preferences Checks
 * DESCRIPTION:
 * What a visitor sets on the new pages and finds again on the next one: the
 * theme of the footer and the reading settings of the header, whose fields are
 * those a11y_prefs.js knows. Also the anchors of the former one-page site, and
 * what the visit counter sends, and when. site-structure.playwright.cjs runs these.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const seo = require('#site-seo/seo.config.json');
const products = require('../../lib/products.cjs');

const LAYOUT_ROUTE = `/${products.name('layout', 'route')}`;
const FORMER_ANCHOR = 'keyboard_frequences';
const FORMER_SECTIONS = `${LAYOUT_ROUTE}/presentation`;
const SITE = seo.origin;
const COUNTER = `https://${seo.statistics.goatcounter_code}.goatcounter.com/count`;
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
	// The closed dialog gives the focus back, once the browser has closed it.
	await page.waitForFunction(() => document.activeElement.matches('.settings-button'));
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

/** An address no anchor is written like is no former one: the page works, and follows the others. */
async function exerciseUnreadableAnchor(page, address) {
	await page.goto('about:blank');
	await page.goto(`${address('/')}#%`, { waitUntil: 'networkidle' });
	const other = await page.context().newPage();
	try {
		await other.goto(address('/'), { waitUntil: 'networkidle' });
		await other.locator('.themes [value=dark]').check();
		await page.waitForFunction(() => document.documentElement.dataset.theme === 'dark');
		await other.locator('.themes [value=system]').check();
		await page.waitForFunction(() => document.documentElement.dataset.theme === undefined);
	} finally {
		await other.close();
	}
}

/**
 * On the published site a page view is one request to the counter and to no
 * other host; a copy of the site, a driven browser and one that asks not to be
 * tracked send none. The published origin is answered from the served build.
 */
async function exerciseCounter(page, origin, basePath) {
	const context = await page.context().browser().newContext({ serviceWorkers: 'block' });
	const visits = [];
	await context.route('**/*', async (route) => {
		const url = new URL(route.request().url());
		if (url.origin === new URL(COUNTER).origin) {
			visits.push({ visit: url.searchParams, headers: await route.request().allHeaders() });
			return route.fulfill({ status: 200, body: '' });
		}
		if (url.origin === origin) return route.continue();
		assert.equal(url.origin, SITE, 'No other host is asked');
		return route.fulfill({
			response: await route.fetch({ url: origin + url.pathname + url.search })
		});
	});
	const view = async (address, state) => {
		const visitor = await context.newPage();
		await visitor.addInitScript((values) => {
			for (const [name, value] of Object.entries(values))
				Object.defineProperty(Navigator.prototype, name, { get: () => value });
		}, state);
		await visitor.goto(address, { waitUntil: 'networkidle' });
		await visitor.waitForTimeout(QUIET_MS);
		await visitor.close();
		return visits.splice(0);
	};
	try {
		const reader = { webdriver: false };
		if (basePath !== '') {
			assert.deepEqual(await view(`${SITE}${basePath}/`, reader), [], 'The preview counts none');
			return;
		}
		assert.deepEqual(await view(`${origin}/`, reader), [], 'A copy of the site counts none');
		assert.deepEqual(await view(`${SITE}/`, { webdriver: true }), [], 'A driven browser: none');
		for (const refusal of [{ globalPrivacyControl: true }, { doNotTrack: '1' }])
			assert.deepEqual(await view(`${SITE}/`, { ...reader, ...refusal }), [], 'A refusal holds');
		const [{ visit, headers }, ...more] = await view(SITE + LAYOUT_ROUTE, reader);
		assert.deepEqual(more, [], 'One page view is one visit');
		assert.deepEqual([...visit.keys()], ['p', 't', 's'], 'Only the page and the screen are told');
		assert.equal(visit.get('p'), LAYOUT_ROUTE);
		assert.equal(headers.cookie, undefined, 'No cookie is sent');
	} finally {
		await context.close();
	}
}

/** Every preference check, on one page that keeps its storage from step to step. */
async function exercisePreferences(page, origin, basePath) {
	const address = (route) => origin + basePath + route;
	await exerciseTheme(page, address);
	await exerciseReadingSettings(page, address);
	await exerciseFormerAnchor(page, address);
	await exerciseUnreadableAnchor(page, address);
	await exerciseCounter(page, origin, basePath);
}

module.exports = { exercisePreferences };
