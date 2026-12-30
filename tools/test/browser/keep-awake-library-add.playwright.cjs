// Drives the anti-sleep library page's « Ajouter » in Chromium with a fake host.
'use strict';
const { abs: repoAbs } = require('#paths');
const assert = require('node:assert/strict');
const path = require('node:path');
const fs = require('node:fs');
const http = require('node:http');
const { chromium } = require('playwright');

// The macOS and Linux hosts sent the starters' empty lists as {}: the page's
// redraw threw on them, so an added target never appeared and no status line
// said why. The page must draw an added text target, and must show an error
// for a document whose lists are not arrays instead of failing silently.

const SHARED = repoAbs('ergoptia.shared');

/**
 * Serves common/ read-only on a loopback port.
 * @returns {Promise<http.Server>}
 */
async function serve() {
	const server = http.createServer((request, response) => {
		const file = path.resolve(SHARED, '.' + new URL(request.url, 'http://localhost').pathname);
		if (!file.startsWith(SHARED + path.sep)) {
			response.writeHead(404).end();
			return;
		}
		let content;
		try {
			content = fs.readFileSync(file);
		} catch (_) {
			response.writeHead(404).end();
			return;
		}
		response.setHeader(
			'content-type',
			file.endsWith('.js')
				? 'text/javascript'
				: file.endsWith('.css')
					? 'text/css'
					: file.endsWith('.json')
						? 'application/json'
						: 'text/html'
		);
		response.end(content);
	});
	await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
	return server;
}

/**
 * Opens the page behind a fake host that answers ready with the starters and
 * applies put_target to its copy of the document.
 * @param {import('playwright').Browser} browser
 * @param {string} base
 * @returns {Promise<import('playwright').Page>}
 */
async function openPage(browser, base) {
	const page = await browser.newPage();
	const errors = [];
	page.on('pageerror', (error) => errors.push(error.message));
	page.errors = errors;
	await page.addInitScript(() => {
		window.posted = [];
		const read = async (rel) => (await fetch('/' + rel)).json();
		const host = async (message) => {
			window.posted.push(message);
			if (message.action === 'ready') {
				const starters = await read('shortcuts/data/keep_awake_presets.json');
				window.hostDoc = {
					version: starters.version,
					active: starters.default_active,
					presets: starters.presets
				};
				window.initData({
					strings: await read('core/i18n/data/locales/en.json'),
					os: 'macos',
					defaults: await read('shortcuts/data/auto_click_defaults.json'),
					doc: window.hostDoc,
					thumbnails: {}
				});
			} else if (message.action === 'edit' && message.op === 'put_target') {
				const [id, kind, target] = message.args;
				window.hostDoc.presets.find((p) => p.id === id)[kind].push(target);
				window.onDoc({ doc: window.hostDoc, thumbnails: {}, ok: true });
			}
		};
		window.webkit = {
			messageHandlers: {
				hsKeepAwake: { postMessage: (message) => setTimeout(() => host(message)) }
			}
		};
	});
	await page.goto(base + '/ui/keep_awake_library/index.html');
	await page.waitForFunction(() => window.hostDoc !== undefined);
	return page;
}

async function main() {
	const server = await serve();
	const base = `http://127.0.0.1:${server.address().port}`;
	let browser;
	try {
		browser = await chromium.launch({
			headless: true,
			...(process.env.CHROMIUM_EXECUTABLE
				? { executablePath: process.env.CHROMIUM_EXECUTABLE }
				: {}),
			args: ['--no-sandbox']
		});

		// « Ajouter » on the active « simple » preset, whose lists start empty.
		const page = await openPage(browser, base);
		assert.equal(await page.locator('#texts .target').count(), 0, 'simple starts with no text');
		assert.equal(await page.locator('#texts-empty').isHidden(), false, 'the empty hint shows');
		await page.locator('#input-variants').fill('Allow once | Autoriser une fois');
		await page.locator('#btn-add-text').click();
		await page.locator('#texts .target').first().waitFor();
		assert.equal(
			await page.locator('#texts .target .variants').first().textContent(),
			'Allow once · Autoriser une fois',
			'the added text target is drawn'
		);
		const edit = await page.evaluate(() => window.posted.find((m) => m.action === 'edit'));
		assert.deepEqual(
			edit.args.slice(0, 2),
			['simple', 'texts'],
			'the edit targets the shown preset'
		);
		assert.equal(await page.locator('#status').getAttribute('class'), 'status', 'no error');
		assert.deepEqual(page.errors, [], 'the page raised nothing');

		// An empty « Ajouter » sends nothing and returns to the caption field.
		const before = await page.evaluate(() => window.posted.length);
		await page.locator('#btn-add-text').click();
		assert.equal(await page.evaluate(() => window.posted.length), before, 'nothing is posted');
		assert.equal(await page.evaluate(() => document.activeElement.id), 'input-variants');

		// A document whose lists are objects is refused visibly, the shown one kept.
		await page
			.evaluate(() => {
				const broken = JSON.parse(JSON.stringify(window.hostDoc));
				broken.presets[0].images = {};
				window.onDoc({ doc: broken, thumbnails: {}, ok: true });
			})
			.catch(() => {});
		// The page's own English error stays in the console: the status line says
		// the refusal in the user's language (i18n-raw-reason-2026-12-16).
		const status = page.locator('#status');
		const unexpected = await page.evaluate(() =>
			window
				._t('keepawake.library.refused')
				.replace('{1}', window._t('keepawake.library.reason.other'))
		);
		assert.equal(await status.textContent(), unexpected, 'the status says the refusal in words');
		assert.doesNotMatch(await status.textContent(), /simple\.images/, 'never the English detail');
		assert.equal(await status.getAttribute('class'), 'status error', 'as an error');
		assert.equal(await page.locator('#texts .target').count(), 1, 'the shown document stays');

		// A host refusal code reaches the status line as its sentence, an unknown
		// code as the generic one.
		await page.evaluate(() => window.onFailure({ reason: 'preset_last' }));
		assert.equal(
			await status.textContent(),
			await page.evaluate(() =>
				window
					._t('keepawake.library.refused')
					.replace('{1}', window._t('keepawake.library.reason.preset_last'))
			),
			'a known code is shown as its sentence'
		);
		await page.evaluate(() => window.onFailure({ reason: 'host_error' }));
		assert.equal(
			await status.textContent(),
			unexpected,
			'an unknown code is shown as the generic sentence'
		);
		console.log('anti-sleep library page draws added targets and shows every failure in Chromium');
	} finally {
		if (browser) await browser.close();
		await new Promise((resolve) => server.close(resolve));
	}
}
main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
