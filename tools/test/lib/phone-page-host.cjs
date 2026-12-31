// tools/test/lib/phone-page-host.cjs

/**
 * ==============================================================================
 * MODULE: A Phone Application, For A Page In A Browser
 * DESCRIPTION:
 * Opens a page of phone-pages.cjs in Chromium as WebPage.java and WebPage.swift
 * do: each file from the built folder with the policy of the applications, every
 * other address refused, and messages through a port.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { chromium } = require('playwright');
const repoPaths = require('#paths');
const { build } = require(repoPaths.abs('tools.build', 'phone-pages.cjs'));

const RULES = JSON.parse(
	fs.readFileSync(
		repoPaths.abs('packages', 'features', 'touch-keyboard', 'catalog/common/app_pages.json'),
		'utf8'
	)
);

/**
 * Builds a page and gives what opens it.
 * @param {{index: string, beside?: string, texts?: string[]}} page - The page, as in PAGES.
 * @returns {Promise<{folder: string, open: Function, close: Function}>}
 */
async function host(page) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'phone-page-'));
	await build(page, folder);
	const browser = await chromium.launch(
		process.env.CHROMIUM_EXECUTABLE ? { executablePath: process.env.CHROMIUM_EXECUTABLE } : {}
	);

	/** Opens the page; `asked` holds every address it asked for that no phone would give. */
	async function open({ lang = 'fr', context = {}, joins = true } = {}) {
		const view = await browser.newPage({ viewport: { width: 412, height: 915 }, ...context });
		const refused = [];
		const errors = [];
		view.on('pageerror', (error) => errors.push(error.message));
		view.on('console', (line) => line.type() === 'error' && errors.push(line.text()));
		await view.route('**/*', async (route) => {
			const { origin, pathname } = new URL(route.request().url());
			const file = path.join(folder, pathname.replace(/^\/[^/]+\//, ''));
			const kind = RULES.files.find(({ ending }) => file.endsWith(`.${ending}`));
			if (`${origin}/` !== RULES.origin || !kind || !fs.existsSync(file)) {
				refused.push(route.request().url());
				return route.fulfill({ status: 404, body: '' });
			}
			return route.fulfill({
				body: fs.readFileSync(file),
				contentType: `${kind.mime}; charset=utf-8`,
				headers: { 'Content-Security-Policy': RULES.policy }
			});
		});
		await view.goto(`${RULES.origin}page/index.html?lang=${lang}`);
		if (joins)
			await view.evaluate(() => {
				const { port1, port2 } = new MessageChannel();
				window.testPort = port1;
				window.testHeard = [];
				port1.onmessage = ({ data }) => window.testHeard.push(JSON.parse(data));
				window.postMessage('', '*', [port2]);
			});
		return {
			view,
			refused,
			errors,
			/** Says something to the page, as the application would. */
			say: (what, data = {}) =>
				view.evaluate(
					(text) => window.testPort.postMessage(text),
					JSON.stringify({ ...data, v: RULES.version, do: what })
				),
			/** Waits for the page to say something, the first time it was not read yet. */
			async heard(what) {
				const read = await view.waitForFunction((name) => {
					const at = window.testHeard.findIndex((message) => message.do === name);
					return at < 0 ? null : window.testHeard.splice(at, 1)[0];
				}, what);
				return read.jsonValue();
			}
		};
	}

	async function close() {
		await browser.close();
		fs.rmSync(folder, { recursive: true, force: true });
	}
	return { folder, open, close };
}

module.exports = Object.freeze({ RULES, host });
