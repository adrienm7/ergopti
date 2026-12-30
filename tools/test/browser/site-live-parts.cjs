// tools/test/browser/site-live-parts.cjs

/**
 * ==============================================================================
 * MODULE: Site Live Parts Checks
 * DESCRIPTION:
 * The small live parts of the product pages: the tap-hold keys answer a tap and
 * a hold as the app does, each download button says what its file weighs in the
 * release GitHub describes and keeps its link when GitHub does not answer, and
 * the address of a question opens its answer. The windows of statistics open on
 * a click. The footer leads to the legal pages only once their facts say the
 * publisher approved them.
 * site-structure.playwright.cjs runs these.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const products = require('../../lib/product/products.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');

const APP = `/${products.name('app', 'route')}`;
const APP_FILE = products.name('app', 'asset_stem');
const LAYOUT_FILE = products.name('layout', 'asset_stem');
const API = 'https://api.github.com/**';
const FILES = 'https://example.test/files/';
/** A release under the macOS app's older name, with both of its archives. */
const RELEASE = Object.freeze({
	[`${APP_FILE}.exe`]: 28_580_352,
	[`${APP_FILE}.exe.sig`]: 89,
	'Former.app.zip': 40_828_577,
	[`${APP_FILE}-android.apk`]: 2_512_000,
	'Former.app.tar.xz': 24_000_744,
	[`${LAYOUT_FILE}_windows.exe`]: 1_662_976,
	[`${LAYOUT_FILE}_macOS.zip`]: 309_047,
	[`${LAYOUT_FILE}_xkb.zip`]: 54_118
});
/** The release has no file for iOS: its button has no size, and the ones after it still have theirs. */
const SIZES = ['28.6 MB', '40.8 MB', '2.5 MB', null, '1.7 MB', '309 kB', '54 kB'];
/** Longer than any delay the app uses. */
const HELD_MS = 700;

/** The role a card shows, and what the page says of it. */
async function answer(page, card) {
	return {
		role: await card.locator('[data-active]').evaluateAll((all) => all.map((e) => e.dataset.role)),
		said: await page.locator('.tapholds + [role=status]').textContent()
	};
}

/** A tap and a hold, by mouse and by keyboard, answer with the role the card names. */
async function exerciseTapHold(page, address) {
	await page.goto(`${address}${APP}`, { waitUntil: 'networkidle' });
	const card = page.locator('.tapholds > li').first();
	const button = card.getByRole('button');
	const written = async (role) =>
		(await card.locator(`[data-role=${role}] dd`).textContent()).trim();
	const expectRole = async (role, how) => {
		const { role: shown, said } = await answer(page, card);
		assert.deepEqual(shown, [role], `${how} shows the ${role}`);
		assert.ok(said.endsWith(await written(role)), `${how} is said: ${said}`);
	};
	await button.click();
	await expectRole('tap', 'A click');
	await button.click({ delay: HELD_MS });
	await expectRole('hold', 'A long press');
	await button.press('Space');
	await expectRole('tap', 'Space');
	await page.keyboard.down('Enter');
	await page.waitForTimeout(HELD_MS);
	await page.keyboard.up('Enter');
	await expectRole('hold', 'Enter held');
}

/** The buttons as the download page shows them, once GitHub answered or refused. */
async function downloads(page, address, reply) {
	await page.unrouteAll();
	await page.route(API, (route) => route.fulfill(reply));
	await page.goto(`${address}/download`, { waitUntil: 'networkidle' });
	// A second choice of file is out of sight until a release holds it.
	return page.locator('[data-files]:not([data-pending])').evaluateAll((buttons) =>
		buttons.map((button) => ({
			href: button.href,
			height: button.offsetHeight,
			size: button.querySelector('.size')?.textContent ?? null
		}))
	);
}

/** Each button has the size of its own file; without an answer it keeps its link and its height. */
async function exerciseDownloads(page, address) {
	const assets = Object.entries(RELEASE).map(([name, size]) => ({
		name,
		size,
		browser_download_url: FILES + name
	}));
	const headers = { 'access-control-allow-origin': '*' };
	const found = await downloads(page, address, { json: { assets }, headers });
	assert.deepEqual(
		found.map(({ size }) => size),
		SIZES,
		'Each button says what its file weighs'
	);
	assert.equal(
		found[1].href,
		`${FILES}Former.app.zip`,
		'macOS goes straight to its file, whatever its name'
	);
	const refused = await downloads(page, address, { status: 403, json: {}, headers });
	assert.ok(
		refused.every(({ size }) => size === null),
		'No answer, no size'
	);
	assert.ok(
		refused.every(({ href }) => href.includes('/adrienm7/ergopti/releases')),
		'The links remain'
	);
	assert.deepEqual(
		refused.map(({ height }) => height),
		found.map(({ height }) => height),
		'A size that comes moves nothing'
	);
}

/** The address of a question opens it. */
async function exerciseQuestions(page, address) {
	await page.goto(`${address}${APP}/help#remove`, { waitUntil: 'networkidle' });
	assert.ok(
		await page.locator('#remove').isVisible(),
		'The address of a question opens its answer'
	);
}

/** The variables page runs the app's template engine, all its scripts, on what the visitor writes. */
async function exerciseTemplateField(page, address) {
	for (const language of ['', '/fr']) {
		// Left while it still loads its last module, the page would report it as failed (WebKit).
		await page.goto(`${address}${language}${APP}/text-expansion/variables`, {
			waitUntil: 'networkidle'
		});
		const output = page.locator('.template output');
		await page.waitForFunction(() => document.querySelector('.template output').textContent);
		await page.locator('.template textarea').fill('{calc:6*7|number_words:en}');
		assert.equal(
			await output.textContent(),
			'forty-two',
			`${language || '/'} works out a template`
		);
	}
}

/** The texts of a page laid out justified on several lines, by the name of their element. */
function justified(page) {
	return page.locator('main :is(h1, h2, h3, p, li, dd, button, summary)').evaluateAll((texts) =>
		texts
			.filter((text) => {
				const { textAlign, fontSize } = getComputedStyle(text);
				const lines = document.createRange();
				lines.selectNodeContents(text);
				const bottoms = Array.from(lines.getClientRects(), ({ bottom }) => bottom);
				const wraps = Math.max(...bottoms) - Math.min(...bottoms) > parseFloat(fontSize);
				return textAlign === 'justify' && wraps;
			})
			.map((text) => text.localName)
	);
}

/** Paragraphs fill their lines on a wide screen: never a title, a phone, nor a reader who refused it. */
async function exerciseJustification(page, address) {
	const route = '/fr/legal/privacy';
	const size = page.viewportSize();
	await page.setViewportSize({ width: 1280, height: 900 });
	await page.goto(`${address}/`, { waitUntil: 'networkidle' });
	const centred = await page
		.locator('main :is(.figures strong, .articles li, .intro p)')
		.evaluateAll((texts) => texts.map((text) => getComputedStyle(text).textAlign));
	assert.ok(centred.length > 0, 'The home page has centred texts');
	assert.deepEqual([...new Set(centred)], ['center'], 'Justification leaves centred texts alone');
	await page.setViewportSize({ width: 1280, height: 900 });
	await page.goto(`${address}${route}`, { waitUntil: 'networkidle' });
	const wide = await justified(page);
	assert.ok(wide.includes('p'), `The paragraphs of a page are justified on a wide screen`);
	assert.deepEqual(
		wide.filter((text) => !['p', 'li', 'dd'].includes(text)),
		[],
		`Only the running text of a page is justified`
	);
	await page.evaluate(() => document.documentElement.setAttribute('data-a11y-align', 'start'));
	assert.deepEqual(await justified(page), [], `The reader's setting aligns a page to the start`);
	await page.evaluate(() => document.documentElement.removeAttribute('data-a11y-align'));
	await page.setViewportSize({ width: 390, height: 844 });
	assert.deepEqual(await justified(page), [], `Nothing is justified on a phone`);
	await page.setViewportSize(size);
}

/** The least contrast between a letter and its key on the drawing that is shown. */
const leastContrast = () => {
	const canvas = document.createElement('canvas').getContext('2d', { willReadFrequently: true });
	const luminance = (colour) => {
		canvas.clearRect(0, 0, 1, 1);
		canvas.fillStyle = colour;
		canvas.fillRect(0, 0, 1, 1);
		const [red, green, blue] = [...canvas.getImageData(0, 0, 1, 1).data]
			.map((value) => value / 255)
			.map((value) => (value <= 0.04045 ? value / 12.92 : ((value + 0.055) / 1.055) ** 2.4));
		return 0.2126 * red + 0.7152 * green + 0.0722 * blue;
	};
	const fill = (key, part) => luminance(getComputedStyle(key.querySelector(part)).fill);
	const ratios = [...document.querySelectorAll('.layered .chosen .keyviz-key')]
		.filter((key) => key.querySelector('.keyviz-legend'))
		.map((key) => [fill(key, '.keyviz-cap'), fill(key, '.keyviz-legend')].sort((a, b) => b - a))
		.map(([light, dark]) => (light + 0.05) / (dark + 0.05));
	return { keys: ratios.length, least: Math.min(...ratios) };
};

/** The layout coloured by use: its caption names the busiest keys, and every letter stays readable. */
async function exerciseFrequency(page, address) {
	for (const colorScheme of ['light', 'dark']) {
		await page.emulateMedia({ colorScheme });
		await page.goto(`${address}/ergopti`, { waitUntil: 'networkidle' });
		await page.locator('.layer-choice select').selectOption('frequency');
		await page.locator('.layered[data-drawn]').waitFor();
		assert.match(await page.locator('.layered figcaption .chosen').textContent(), /E\u00a0\(\d+/);
		const { keys, least } = await page.evaluate(leastContrast);
		assert.ok(keys > 40, `The ${colorScheme} drawing shows the letters`);
		assert.ok(least >= 7, `The letters keep 7:1 in the ${colorScheme} theme: ${least.toFixed(2)}`);
	}
	await page.emulateMedia({ colorScheme: null });
}

/** A roll numbers its keys in the order they are pressed, and they type its letters. */
async function exerciseRolls(page, address) {
	await page.goto(`${address}/ergopti`, { waitUntil: 'networkidle' });
	const list = page.locator('.layer-choice select');
	const rolls = await list
		.locator('option[value^="roll-"]')
		.evaluateAll((options) => options.map(({ value }) => value));
	assert.ok(rolls.length > 0, 'The list offers rolls');
	for (const roll of rolls) {
		const { caption } = await list
			.locator(`option[value="${roll}"]`)
			.evaluate((option) => option.dataset);
		await list.selectOption(roll);
		await page.locator('.layered figcaption .chosen', { hasText: caption }).waitFor();
		const typed = await page
			.locator('.layered .chosen .keyviz-key:has(.keyviz-badge)')
			.evaluateAll((keys) =>
				keys
					.map((key) => [
						key.querySelector('.keyviz-badge').textContent,
						key.querySelector('.keyviz-legend').textContent
					])
					.sort(([a], [b]) => a - b)
					.map(([, letter]) => letter)
					.join('')
			);
		assert.equal(`roll-${typed}`, roll, 'The numbered keys type the roll');
	}
}

/** The footer lists the legal pages only once their publisher approved them. */
async function exerciseLegalPages(page, address) {
	const { reviewed } = require(repoPaths.abs('site', 'content/legal/facts.json'));
	for (const language of ['', '/fr']) {
		await page.goto(`${address}${language}/accessibility`, { waitUntil: 'networkidle' });
		assert.equal(
			await page.locator('a[href*="legal/"]').count(),
			reviewed ? 3 : 0,
			`The footer of ${language || '/'} lists the legal pages only once approved`
		);
	}
}

/**
 * The film: nothing of it is fetched before a click, which puts a captioned player in the
 * poster's place; a release without a film gives the poster back and says so.
 */
async function exerciseFilm(page, address) {
	const asked = [];
	let filmAsked;
	const film404 = new Promise((resolve) => {
		filmAsked = resolve;
	});
	page.on('request', (request) => {
		if (/\.(?:mp4|vtt)$/.test(new URL(request.url()).pathname)) asked.push(request.url());
	});
	// Held until the player is checked: its answer takes the player away.
	await page.route('**/*.mp4', (route) => {
		filmAsked(() => route.fulfill({ status: 404, body: '' }));
	});
	await page.goto(`${address}/fr${APP}`, { waitUntil: 'networkidle' });
	const link = page.locator('.film a');
	await link.scrollIntoViewIfNeeded();
	const film = await link.getAttribute('href');
	assert.deepEqual(asked, [], 'Nothing of the film is fetched before a click');
	await link.click();
	const video = page.locator('.film video');
	await video.waitFor();
	const state = await video.evaluate((element) => ({
		src: element.src,
		controls: element.controls,
		name: element.getAttribute('aria-label'),
		focused: document.activeElement === element,
		tracks: [...element.querySelectorAll('track')].map((track) => [track.srclang, track.default])
	}));
	assert.deepEqual(
		{ ...state, name: Boolean(state.name) },
		{
			src: film,
			controls: true,
			name: true,
			focused: true,
			tracks: [
				['en', false],
				['fr', true]
			]
		},
		'The player has its name, its controls and the captions of the page'
	);
	const answer = await film404;
	await answer();
	await link.waitFor();
	assert.notEqual(await page.locator('.film [role=status]').textContent(), '', 'The lack is said');
}

/** Both windows of statistics open on a click, in the page's language, and fetch nothing before. */
async function exerciseDashboards(page, address) {
	const asked = [];
	const errors = [];
	page.on('request', (request) => {
		if (/_prefetch\.json$|\/metrics_/.test(new URL(request.url()).pathname))
			asked.push(request.url());
	});
	page.on('pageerror', (error) => errors.push(error.message));
	/** The window took the focus and came on screen; `:focus` does not match a frame in Chromium. */
	const focused = (name) =>
		page.waitForFunction((id) => {
			const { activeElement } = document;
			const { top } = activeElement.getBoundingClientRect();
			return activeElement.src?.includes(id) && top >= 0 && top < innerHeight;
		}, name);
	for (const [language, heading] of [
		['', /words per minute/],
		['/fr', /mots par minute/]
	]) {
		asked.length = 0;
		await page.goto(`${address}${language}${APP}/statistics`, { waitUntil: 'networkidle' });
		assert.deepEqual(asked, [], 'Nothing of the dashboards is fetched before a click');
		const box = page.locator('[data-dashboards]');
		const shown = page.frameLocator('[data-window] iframe');
		await box.locator('button[value=typing]').click();
		await shown.getByRole('heading', { name: heading }).waitFor();
		await focused('metrics_typing');
		assert.notEqual(await box.locator('[role=status]').textContent(), '', 'The opening is said');
		await box.locator('button[value=apps]').click();
		await focused('metrics_apps');
		assert.equal(await box.locator('iframe').count(), 1, 'One window takes the place of the other');
		assert.equal(
			await box.locator('button[aria-pressed=true]').getAttribute('value'),
			'apps',
			'The button of the open window is marked'
		);
	}
	assert.deepEqual(errors, [], 'The windows open without an error');
}

async function exerciseLiveParts(page, origin, basePath) {
	const address = origin + basePath;
	await exerciseTapHold(page, address);
	// A context of its own: the browser logs the refusal this check asks for.
	const context = await page.context().browser().newContext({ serviceWorkers: 'block' });
	try {
		await exerciseDownloads(await context.newPage(), address);
		await exerciseFilm(await context.newPage(), address);
	} finally {
		await context.close();
	}
	await exerciseQuestions(page, address);
	await exerciseTemplateField(page, address);
	await exerciseDashboards(page, address);
	await exerciseJustification(page, address);
	await exerciseFrequency(page, address);
	await exerciseRolls(page, address);
	await exerciseLegalPages(page, address);
}

module.exports = { exerciseLiveParts };
