// tools/dev/site/window-pictures.cjs

/**
 * ==============================================================================
 * MODULE: Pictures Of The App's Windows
 * DESCRIPTION:
 * Photographs the windows of the app for the guides of the website, from the real
 * pages filled by the fixtures of the browser checks: each window a feature opens,
 * in each language of the site, in the light and the dark theme.
 *
 * FEATURES & RATIONALE:
 * 1. Nothing lists the windows: a feature names those it opens (« covers.windows »)
 *    and a window a fixture can fill is photographed. A new one is seen by the gate.
 * 2. No hand-made picture: what a person sees on the site is what the page draws.
 *
 * USAGE:
 *   npm run pictures:windows                    every window
 *   npm run pictures:windows -- <window> …      these only
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const { chromium } = require('playwright');
const sharp = require('sharp');
const { APP_SERVE_ROOT, serveStatic } = require('../../test/lib/app-window-host.cjs');
const { chromiumExecutable } = require('../../test/lib/chromium-executable.cjs');
const { sizeOf, withFilledWindow } = require('../../test/lib/app-window-visit.cjs');
const { WINDOWS } = require('../../test/browser/app-windows-fixtures.cjs');
const { readAll } = require('../../lib/features/user-features.cjs');
const {
	LANGUAGES,
	THEMES,
	pictureFile,
	windowsOf
} = require('../../lib/features/window_pictures.cjs');

/** Sharp on a phone's dense screen, where a page shows the window smaller than it is. */
const SCALE = 1.5;
const QUALITY = 80;
const WINDOWS_AT_ONCE = 4;

/** Photographs one window in one language and one theme. */
async function photograph(browser, origin, { target, locale, theme }) {
	const file = pictureFile(target.id, locale, theme);
	const context = { viewport: sizeOf(target), deviceScaleFactor: SCALE, colorScheme: theme };
	const png = await withFilledWindow(
		browser,
		origin,
		target,
		{ locale, context, where: file },
		async (page) => {
			await page.evaluate(() => document.fonts.ready);
			return page.screenshot({ animations: 'disabled', caret: 'hide' });
		}
	);
	await sharp(png).webp({ quality: QUALITY, effort: 6 }).toFile(file);
	return fs.statSync(file).size;
}

async function main(asked = process.argv.slice(2)) {
	const known = [...new Set([...windowsOf(readAll().files).values()].flat())];
	const unknown = asked.filter((id) => !known.includes(id));
	if (unknown.length > 0)
		throw new Error(`window-pictures: no feature shows ${unknown.join(', ')}`);
	const shots = (asked.length > 0 ? asked : known).flatMap((id) => {
		const target = WINDOWS.find((window) => window.id === id);
		return LANGUAGES.flatMap((locale) => THEMES.map((theme) => ({ target, locale, theme })));
	});
	const browser = await chromium.launch({ executablePath: chromiumExecutable(chromium) });
	const server = await serveStatic(APP_SERVE_ROOT, 0);
	try {
		const origin = `http://127.0.0.1:${server.address().port}`;
		const sizes = [];
		const worker = async () => {
			for (let shot = shots.shift(); shot; shot = shots.shift())
				sizes.push(await photograph(browser, origin, shot));
		};
		await Promise.all(Array.from({ length: WINDOWS_AT_ONCE }, worker));
		const total = sizes.reduce((sum, size) => sum + size, 0);
		console.log(`window-pictures: ${sizes.length} pictures, ${Math.round(total / 1024)} KB`);
	} finally {
		await browser.close();
		server.close();
	}
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
