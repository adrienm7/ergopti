// tools/test/browser/hotstring-editor-turned-off.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Turned-Off Entries
 * DESCRIPTION:
 * Opens the real personal hotstring editor in Chromium (WebView2, Windows) and
 * WebKit (WKWebView and WebKitGTK, macOS and Linux) behind the fake host and
 * checks the « On » state an entry now has: a duplicate trigger can be saved
 * turned off or can turn the other entry off, a turned-off row says « Off »
 * in the list, takes part in no conflict, and the save sends `enabled: false`
 * to the host only for the rows that are off.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	APP_FOLDER,
	APP_SERVE_ROOT,
	serveStatic,
	installFakeHost
} = require('../lib/app-window-host.cjs');
const editors = require('./app-windows-fixtures/editors.cjs');

const PAGE = `/${APP_FOLDER}/_shared/ui/hotstring_editor/index.html`;
const TARGET = editors.find((window) => window.id === 'hotstring_editor');
const ENGINES = [
	{ engine: 'chromium', family: 'windows' },
	{ engine: 'webkit', family: 'macos' }
];

/** Opens the filled editor in English. */
async function openEditor(browser, origin, family) {
	const page = await browser.newPage({ viewport: { width: 1000, height: 800 } });
	const errors = [];
	page.on('pageerror', (error) => errors.push(error.message));
	await page.addInitScript(installFakeHost, {
		bridge: TARGET.bridge,
		family,
		locale: 'en',
		host: null
	});
	await page.goto(origin + PAGE);
	await TARGET.fill(page);
	await page.locator(TARGET.ready).first().waitFor();
	return { page, errors };
}

/** Types a new entry whose trigger the library already has and saves it. */
async function saveDuplicate(page) {
	await page.click('.btn-add');
	await page.locator('#entry-modal.on').waitFor();
	// The form puts the focus on the trigger a moment after it opens.
	await page.waitForFunction(
		() => document.activeElement && document.activeElement.id === 'e-trig'
	);
	await page.click('#e-trig');
	await page.keyboard.type('sig★');
	await page.click('#e-out');
	await page.keyboard.type('Autre');
	await page.click('#entry-modal button[onclick="saveEntry(false)"]');
	await page.locator('#confirm-modal.on').waitFor();
}

/** The last save's rows with their state, by trigger and output. */
const lastSave = (page) =>
	page.evaluate(() => {
		const saves = window.__hostMessages.filter((m) => m && m.action === 'save');
		const payload =
			saves[saves.length - 1].data || saves[saves.length - 1].payload || saves[saves.length - 1];
		const rows = [];
		Object.values(payload.sections).forEach((s) =>
			s.entries.forEach((e) =>
				rows.push([e.trigger, e.output, 'enabled' in e ? e.enabled : 'absent'])
			)
		);
		return rows.filter((r) => r[0] === 'sig★');
	});

async function checkEngine(playwright, origin, { engine, family }) {
	const browser = await playwright[engine].launch({
		headless: true,
		...(engine === 'chromium' && process.env.CHROMIUM_EXECUTABLE
			? { executablePath: process.env.CHROMIUM_EXECUTABLE }
			: {})
	});
	const label = `${engine}/${family}`;
	try {
		// « Save turned off »: the new row is off, the old one untouched.
		let { page, errors } = await openEditor(browser, origin, family);
		await saveDuplicate(page);
		await page.click('#confirm-alt-1');
		await page.locator('#entry-modal:not(.on)').waitFor({ state: 'attached' });
		let rows = (await lastSave(page)).sort();
		assert.deepEqual(
			rows,
			[
				['sig★', 'Autre', false],
				['sig★', 'Cordialement,\nCamille Martin', 'absent']
			].sort(),
			`${label}: saved turned off`
		);
		assert.equal(await page.locator('.entry-row.off').count(), 1, `${label}: one row is off`);
		assert.match(await page.textContent('.entry-row.off .e-tags'), /Off/);
		assert.equal(
			await page.locator('#conflicts-filter').isHidden(),
			true,
			`${label}: an off row loses nothing`
		);
		assert.deepEqual(errors, [], `${label}: no page error`);
		await page.close();

		// « Turn the other off »: the new row is on, the old one off.
		({ page, errors } = await openEditor(browser, origin, family));
		await saveDuplicate(page);
		await page.click('#confirm-alt-2');
		await page.locator('#entry-modal:not(.on)').waitFor({ state: 'attached' });
		rows = (await lastSave(page)).sort();
		assert.deepEqual(
			rows,
			[
				['sig★', 'Autre', 'absent'],
				['sig★', 'Cordialement,\nCamille Martin', false]
			].sort(),
			`${label}: the other one turned off`
		);

		// Unticking « On » in the form says so and asks nothing.
		await page.click('.btn-add');
		await page.locator('#entry-modal.on').waitFor();
		// The form puts the focus on the trigger a moment after it opens.
		await page.waitForFunction(
			() => document.activeElement && document.activeElement.id === 'e-trig'
		);
		await page.click('#e-trig');
		await page.keyboard.type('adr★x');
		await page.click('#cb-enabled');
		assert.equal(await page.getAttribute('#trig-verdict', 'data-verdict'), 'off');
		await page.click('#e-out');
		await page.keyboard.type('Ailleurs');
		await page.click('#entry-modal button[onclick="saveEntry(false)"]');
		await page.locator('#entry-modal:not(.on)').waitFor({ state: 'attached' });
		assert.equal(
			await page.locator('#confirm-modal.on').count(),
			0,
			`${label}: no question for an off entry`
		);
		assert.deepEqual(errors, [], `${label}: no page error`);
		await page.close();
		console.log(`  ✓  ${label}`);
	} finally {
		await browser.close();
	}
}

(async () => {
	const playwright = require('playwright');
	const server = await serveStatic(APP_SERVE_ROOT, 0);
	try {
		const origin = `http://127.0.0.1:${server.address().port}`;
		const only = process.env.ERGOPTI_HOTSTRING_EDITOR_BROWSERS;
		for (const target of ENGINES) {
			if (only && !only.split(',').includes(target.engine)) continue;
			await checkEngine(playwright, origin, target);
		}
		console.log('hotstring editor turned-off entries: ok');
	} finally {
		server.close();
	}
})().catch((error) => {
	console.error(error);
	process.exit(1);
});
