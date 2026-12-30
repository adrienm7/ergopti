// tools/dev/site/page-pictures.cjs

/**
 * ==============================================================================
 * MODULE: Pictures Of The Site's Pages
 * DESCRIPTION:
 * Photographs the home page and the tabs of the Lab from the built site, to be
 * looked at: each in the light and the dark theme, on a computer, a tablet and a
 * phone. Nothing it writes is committed.
 *
 * USAGE:
 *   npm run build && npm run pictures:site                 the home page and the Lab
 *   npm run pictures:site -- --out=<folder> /ergopti /fr   other pages, another folder
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const http = require('node:http');
const os = require('node:os');
const path = require('node:path');
const { chromium } = require('playwright');
const repoPaths = require('../../lib/repo-paths.cjs');
const { serveRequest } = require('../../test/browser/site-artifact-smoke.playwright.cjs');

const SITE = path.join(repoPaths.REPO_ROOT, 'build');
const LAB = '/fr/lab';
const PAGES = [
	'/fr',
	LAB,
	...['comparer', 'optimiser', 'essayer', 'ergotype'].map((tab) => `${LAB}/${tab}`)
];
const SCREENS = Object.freeze({
	computer: { width: 1280, height: 860 },
	tablet: { width: 820, height: 1100 },
	phone: { width: 390, height: 800 }
});
const THEMES = ['light', 'dark'];
/** The Lab computes its first ranking after the page has loaded. */
const SETTLE_MS = 3500;
const PAGES_AT_ONCE = 4;

async function photograph(browser, origin, { address, screen, theme, folder }) {
	const context = await browser.newContext({
		viewport: SCREENS[screen],
		deviceScaleFactor: 2,
		colorScheme: theme,
		reducedMotion: 'reduce'
	});
	try {
		const page = await context.newPage();
		const answer = await page.goto(origin + address, { waitUntil: 'load' });
		if (!answer.ok()) throw new Error(`page-pictures: ${address} answers ${answer.status()}`);
		await page.waitForTimeout(SETTLE_MS);
		const name = address.split('/').filter(Boolean).join('-') || 'home';
		await page.screenshot({ path: path.join(folder, `${name}-${screen}-${theme}.png`) });
	} finally {
		await context.close();
	}
}

async function main(args = process.argv.slice(2)) {
	if (!fs.existsSync(SITE)) throw new Error('page-pictures: run npm run build first');
	const out = args.find((arg) => arg.startsWith('--out='));
	const folder = path.resolve(
		out ? out.slice('--out='.length) : path.join(os.tmpdir(), 'site-pictures')
	);
	const asked = args.filter((arg) => arg.startsWith('/'));
	fs.mkdirSync(folder, { recursive: true });
	const shots = (asked.length ? asked : PAGES).flatMap((address) =>
		Object.keys(SCREENS).flatMap((screen) =>
			THEMES.map((theme) => ({ address, screen, theme, folder }))
		)
	);
	const count = shots.length;
	// As GitHub Pages serves it: an address without its extension opens its page.
	const server = http.createServer((request, response) =>
		serveRequest(SITE, '', request, response, [])
	);
	await new Promise((resolve, reject) => {
		server.once('error', reject);
		server.listen(0, '127.0.0.1', resolve);
	});
	const browser = await chromium.launch();
	try {
		const origin = `http://127.0.0.1:${server.address().port}`;
		const worker = async () => {
			for (let shot = shots.shift(); shot; shot = shots.shift())
				await photograph(browser, origin, shot);
		};
		await Promise.all(Array.from({ length: PAGES_AT_ONCE }, worker));
	} finally {
		await browser.close();
		server.close();
	}
	console.log(`page-pictures: ${count} pictures in ${folder}`);
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
