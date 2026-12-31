// tools/test/browser/site-downloads.cjs

/**
 * ==============================================================================
 * MODULE: Site Download Checks
 * DESCRIPTION:
 * Each system sees the download made for it, from the first paint and without
 * anything moving; the Linux page shows the way of the distribution chosen,
 * says it, and keeps it. Without a script every system and every way is there.
 * site-structure.playwright.cjs runs these.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { stageOf } = require('../../lib/platform-stages.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');
const products = require('../../lib/product/products.cjs');

const APP = products.name('app', 'display');
const STAGE_WORDS = require(repoPaths.abs('site.learn', 'statuses.json')).en;
/** The stage of the Android app in the words of the site, empty once stable. */
const STAGE = STAGE_WORDS[stageOf('android').shown] ?? '';
const LINUX = 'X11; Linux x86_64; rv:140.0';
/** What Chrome on an Android tablet keeps saying when it asks for the desktop site. */
const TABLET = { platform: 'Linux armv81', maxTouchPoints: 5 };
const ANDROID_LABEL = `See ${APP} for Android${STAGE && ` (${STAGE})`}`;
/** The first button of the pages, by what a browser says of its computer. */
const VISITORS = Object.freeze([
	[
		'Windows NT 10.0; Win64; x64; rv:140.0',
		'Download for Windows',
		/releases\/latest\/download\/.+\.exe$/
	],
	['Macintosh; Intel Mac OS X 10.15; rv:140.0', 'Download for macOS', /download\/macos$/],
	[LINUX, 'Download for Linux', /download\/linux$/],
	['X11; Linux aarch64; rv:140.0', `See ${APP} for Linux`, /download\/linux$/],
	['Android 15; Mobile; rv:140.0', ANDROID_LABEL, /download\/android$/],
	['X11; Linux x86_64', ANDROID_LABEL, /download\/android$/, TABLET],
	// Firefox on an Android tablet asks for the desktop site by itself, and says nothing of Android.
	[
		LINUX,
		ANDROID_LABEL,
		/download\/android$/,
		{ maxTouchPoints: 5 },
		{ hasTouch: true, isMobile: true }
	],
	[LINUX, ANDROID_LABEL, /download\/android$/, { platform: 'Linux aarch64', maxTouchPoints: 5 }],
	[
		LINUX,
		'Download for Linux',
		/download\/linux$/,
		{ platform: 'Linux x86_64', maxTouchPoints: 10 }
	],
	['iPhone; CPU iPhone OS 18_0 like Mac OS X', `See ${APP} for iOS`, /download\/ios$/],
	[
		'Macintosh; Intel Mac OS X 10_15_7',
		`See ${APP} for iOS`,
		/download\/ios$/,
		{ platform: 'MacIntel', maxTouchPoints: 5 }
	],
	['Mobile; rv:48.0', `See ${APP} for computers`, /\/download$/],
	['X11; FreeBSD amd64; rv:140.0', `Download ${APP}`, /\/download$/]
]);
const METHODS = '.methods > article';

/** A visitor of one system, in a context of their own. */
async function withVisitor(browser, computer, options, visit) {
	const context = await browser.newContext({
		serviceWorkers: 'block',
		userAgent: `Mozilla/5.0 (${computer}) Gecko/20100101 Firefox/140.0`,
		...options
	});
	try {
		// The name says it all: the hints would be those of the machine that runs the check.
		await context.addInitScript(() =>
			Object.defineProperty(Navigator.prototype, 'userAgentData', { get: () => undefined })
		);
		await context.route('https://api.github.com/**', (route) =>
			route.fulfill({ json: {}, headers: { 'access-control-allow-origin': '*' } })
		);
		await visit(await context.newPage());
	} finally {
		await context.close();
	}
}

/** The ways to install shown on the Linux page, by their first distribution. */
const shownWays = (page) =>
	page
		.locator(METHODS)
		.evaluateAll((ways) =>
			ways
				.filter((way) => way.offsetHeight > 0)
				.map((way) => way.dataset.distributions.split(' ')[0])
		);

/** The main button of the home page and of the app's names the visitor's system. */
async function exerciseMainButton(browser, address, routes) {
	for (const [computer, text, target, says = {}, screen = {}] of VISITORS)
		await withVisitor(browser, computer, screen, async (page) => {
			await page.addInitScript((words) => {
				for (const [name, value] of Object.entries(words))
					Object.defineProperty(Navigator.prototype, name, { get: () => value });
			}, says);
			for (const route of routes) {
				await page.goto(address + route, { waitUntil: 'networkidle' });
				const buttons = await page
					.locator('.hero .button')
					.evaluateAll((all) =>
						all
							.filter((button) => button.offsetHeight > 0)
							.map((button) => [button.textContent, button.href])
					);
				assert.equal(buttons.length, 1, `${computer}: one main button on ${route}`);
				assert.equal(buttons[0][0], text);
				assert.match(buttons[0][1], target);
			}
		});
}

/** A chosen distribution leaves its way alone, is said, and is there on the next visit. */
async function exerciseDistribution(browser, address) {
	const linux = `${address}/download/linux`;
	await withVisitor(browser, LINUX, {}, async (page) => {
		await page.goto(linux, { waitUntil: 'networkidle' });
		assert.ok((await shownWays(page)).length > 1, 'Every way, until the visitor answers');
		await page.locator('.distribution select').selectOption('manjaro');
		assert.deepEqual(await shownWays(page), ['arch']);
		assert.match(await page.locator('.distribution + [role=status]').textContent(), /Manjaro/);
		await page.reload({ waitUntil: 'networkidle' });
		assert.deepEqual(await shownWays(page), ['arch'], 'The choice is kept');
		assert.equal(await page.locator('.distribution select').inputValue(), 'manjaro');
		assert.equal(
			await page.locator('.distribution + [role=status]').textContent(),
			'',
			'What was not asked for is not said'
		);
		await page.locator('.distribution select').selectOption('');
		await page.reload({ waitUntil: 'networkidle' });
		assert.ok((await shownWays(page)).length > 1, 'And it can be forgotten');
	});
	await withVisitor(browser, `X11; Ubuntu; ${LINUX.slice(5)}`, {}, async (page) => {
		await page.goto(linux, { waitUntil: 'networkidle' });
		assert.deepEqual(await shownWays(page), ['ubuntu'], 'A browser that names its distribution');
	});
}

/**
 * The Android button takes its file from the stable release. On a copy of the site, such as the
 * development one, it then looks in the newest prerelease that has it; the site itself offers
 * stable files alone. It says when none has it. When nothing answers it leads to the list of the releases,
 * never to a file that may not exist.
 */
async function exerciseAndroid(browser, address, routes, copy) {
	const name = `${products.name('app', 'asset_stem')}-android.apk`;
	const carrying = (tag, file = name) => ({
		assets: [
			{
				name: file,
				size: 2.5e6,
				browser_download_url: `https://github.com/adrienm7/ergopti/releases/download/${tag}/${file}`
			}
		]
	});
	const without = carrying('v9.9.9', `${name}.sha256`);
	const found = `Download for Android${STAGE && ` (${STAGE})`} 2.5 MB`;
	const unknown = ['See the published files', /\/releases$/];
	const none = ['No APK published yet', /^$/];
	const prereleases = [without, carrying('v9.9.9-dev.3'), carrying('v9.9.9-dev.2')];
	for (const [stable, newest, text, target] of [
		[carrying('v9.9.9'), null, found, /\/v9\.9\.9\/[^/]+\.apk$/],
		[without, prereleases, ...(copy ? [found, /-dev\.3\//] : none)],
		[without, [without], ...none],
		[without, null, ...(copy ? unknown : none)],
		[null, null, ...unknown]
	])
		await withVisitor(browser, 'Android 15; Mobile; rv:140.0', {}, async (page) => {
			await page.route('https://api.github.com/**', (route) => {
				const json = route.request().url().endsWith('/latest') ? stable : newest;
				return route.fulfill({
					status: json ? 200 : 403,
					json: json ?? {},
					headers: { 'access-control-allow-origin': '*' }
				});
			});
			for (const route of routes) {
				await page.goto(address + route, { waitUntil: 'networkidle' });
				const button = page.locator(`.button[data-files="${name}"]`);
				assert.equal((await button.textContent()).trim(), text, route);
				assert.match(await button.evaluate((element) => element.href), target, route);
				const shown = await page.locator('main').textContent();
				assert.match(shown, new RegExp(STAGE, 'i'), `${route} states the stage`);
			}
		});
}

/** Without a script the page offers everything, and asks nothing it could not answer. */
async function exerciseWithoutScript(browser, address) {
	await withVisitor(browser, LINUX, { javaScriptEnabled: false }, async (page) => {
		await page.goto(`${address}/download/linux`);
		const ways = await page.locator(METHODS).count();
		assert.equal(await page.locator(`${METHODS}:visible`).count(), ways, 'Every way is there');
		assert.equal(await page.locator('.distribution').isVisible(), false);
		await page.goto(`${address}/`);
		assert.equal(await page.locator('.hero .button:visible').textContent(), `Download ${APP}`);
	});
}

/**
 * @param {object} page A page, for its browser.
 * @param {string} origin The served site's origin.
 * @param {string} basePath "" or "/dev".
 * @param {string} appRoute The route of the app's page.
 */
async function exerciseSiteDownloads(page, origin, basePath, appRoute) {
	const browser = page.context().browser();
	const address = origin + basePath;
	await exerciseMainButton(browser, address, ['/', appRoute]);
	await exerciseDistribution(browser, address);
	await exerciseAndroid(
		browser,
		address,
		['/download', '/download/android', appRoute],
		basePath !== ''
	);
	await exerciseWithoutScript(browser, address);
}

module.exports = { exerciseSiteDownloads };
