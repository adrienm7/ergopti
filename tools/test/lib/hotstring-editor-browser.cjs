// tools/test/lib/hotstring-editor-browser.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor in a Browser
 * DESCRIPTION:
 * Opens the real personal hotstring editor behind the fake host in Chromium
 * (WebView2, Windows) and WebKit (WKWebView and WebKitGTK, macOS and Linux) and
 * runs one check in each. Every page a check opens must end without a page error.
 *
 * ERGOPTI_HOTSTRING_EDITOR_BROWSERS (a comma-separated list) narrows the engines
 * on a machine without WebKit; CI runs both.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	APP_FOLDER,
	APP_SERVE_ROOT,
	serveStatic,
	installFakeHost
} = require('./app-window-host.cjs');
const editors = require('../browser/app-windows-fixtures/editors.cjs');

const PAGE = `/${APP_FOLDER}/_shared/ui/hotstring_editor/index.html`;
const TARGET = editors.find((window) => window.id === 'hotstring_editor');
const VIEWPORT = { width: 1000, height: 800 };
const ENGINES = [
	{ engine: 'chromium', family: 'windows' },
	{ engine: 'webkit', family: 'macos' }
];

/** The entry form focuses its trigger once more shortly after it opens. */
const FORM_FOCUS_SETTLE_MS = 300;

/** Presses the entry form's Save. */
const saveForm = (page) => page.click('#entry-modal button[onclick="saveEntry(false)"]');

/**
 * The data of every message of an action the page sent its host, in order.
 * @param {object} page - The page.
 * @param {string} action - The action.
 * @returns {Promise<Array>}
 */
const sent = (page, action) =>
	page.evaluate(
		(name) =>
			window.__hostMessages
				.filter((message) => message && message.action === name)
				.map((message) => message.data ?? message.payload ?? message),
		action
	);

/** Opens the filled editor in English and keeps its page errors. */
async function openEditor(browser, origin, family, errors) {
	const page = await browser.newPage({ viewport: VIEWPORT });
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
	return page;
}

/** Runs the check in one engine. */
async function checkEngine(origin, { engine, family }, check) {
	const chromium = engine === 'chromium' && process.env.CHROMIUM_EXECUTABLE;
	const browser = await require('playwright')[engine].launch({
		headless: true,
		...(chromium ? { executablePath: chromium } : {})
	});
	const label = `${engine}/${family}`;
	const errors = [];
	try {
		await check({
			openEditor: () => openEditor(browser, origin, family, errors),
			label,
			modifier: family === 'macos' ? 'Meta' : 'Control'
		});
		assert.deepEqual(errors, [], `${label}: no page error`);
		console.log(`  ✓  ${label}`);
	} finally {
		await browser.close();
	}
}

/**
 * Runs a check in every engine and ends the process with its result.
 * @param {string} title - What is checked.
 * @param {function({openEditor: function(): Promise<object>, label: string, modifier: string}): Promise<void>} check -
 *   `openEditor` opens one more editor and returns its page; `modifier` is the key
 *   of the system's shortcuts, as Playwright names it.
 */
async function checkEditor(title, check) {
	const only = process.env.ERGOPTI_HOTSTRING_EDITOR_BROWSERS;
	const server = await serveStatic(APP_SERVE_ROOT, 0);
	try {
		const origin = `http://127.0.0.1:${server.address().port}`;
		for (const target of ENGINES)
			if (!only || only.split(',').includes(target.engine))
				await checkEngine(origin, target, check);
		console.log(`hotstring editor ${title}: ok`);
	} catch (error) {
		console.error(error);
		process.exitCode = 1;
	} finally {
		server.close();
	}
}

module.exports = { checkEditor, sent, saveForm, FORM_FOCUS_SETTLE_MS };
