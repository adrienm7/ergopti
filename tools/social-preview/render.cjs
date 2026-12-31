// tools/social-preview/render.cjs

/**
 * ==============================================================================
 * MODULE: Social Preview Renderer
 * DESCRIPTION:
 * Takes the social preview picture with the locked Playwright's Chromium: the
 * one shown when a link to the repository or to the website is shared. It then
 * writes the picture's words in the pages that show it (published.cjs).
 *
 * FEATURES & RATIONALE:
 * 1. A picture whose words do not fit, or heavier than its reader accepts, is
 *    refused and the committed one stays.
 * 2. The picture carries the digest of the page it was taken of, so a gate
 *    without a browser sees when it is older than its source.
 *
 * USAGE: npm run render:social-preview
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const paths = require('#paths');
const { repository } = require(paths.abs('tools', 'site-seo', 'seo.config.json'));
const { SIZE, pageHtml, sourceDigest } = require('./page.cjs');
const { withDigest } = require('./pictures.cjs');
const { PICTURE, PICTURES, writePages } = require('./published.cjs');

/** What measures the page, added to it once it is drawn. */
const MISFITS = path.join(__dirname, 'misfits.js');
/** The free edge around the words and the cards, as a share of the picture. */
const MARGIN = 0.05;

/** GitHub has no API for its own copy, so one step stays by hand. */
const UPLOAD = `[TO DO] The picture changed. Once it is merged, upload it to GitHub by hand:
  file: ${PICTURE.file}
  page: ${repository}/settings (General, Social preview, Edit)`;

/**
 * Starts the browser that draws the preview, with every letter at its own width: an
 * older Chromium rounds each to a whole pixel, and a line that fits leaves its card.
 * @param {import('playwright').BrowserType} chromium
 * @returns {Promise<import('playwright').Browser>}
 */
const launchPreview = (chromium) => chromium.launch({ args: ['--font-render-hinting=none'] });

/**
 * Opens a page of the preview, with no network.
 * @param {import('playwright').Browser} browser
 * @param {string} html
 */
async function openPreview(browser, html) {
	const page = await browser.newPage({ viewport: SIZE, deviceScaleFactor: 1, offline: true });
	await page.setContent(html, { waitUntil: 'load' });
	await page.evaluate(async () => {
		const faces = await Promise.all(
			['', 'italic '].map((style) => document.fonts.load(`${style}800 1rem 'Inter Variable'`))
		);
		if (faces.some((face) => face.length === 0))
			throw new Error('a font of the picture did not load');
		await document.fonts.ready;
		await Promise.all([...document.images].map((image) => image.decode()));
	});
	await page.addScriptTag({ path: MISFITS });
	return page;
}

/**
 * What does not fit on an open preview.
 * @param {import('playwright').Page} page
 * @returns {Promise<string[]>} One sentence per misfit.
 */
const findMisfits = (page) =>
	page.evaluate((margin) => window.SocialPreviewMisfits.find(margin), MARGIN);

/**
 * Takes the picture of a language.
 * @param {import('playwright').Browser} browser
 * @param {string} [language]
 * @returns {Promise<Buffer>} The PNG file.
 */
async function render(browser, language = PICTURE.language) {
	const html = await pageHtml(language);
	const page = await openPreview(browser, html);
	try {
		const wrong = await findMisfits(page);
		if (wrong.length) throw new Error(`the picture does not fit:\n  ${wrong.join('\n  ')}`);
		const file = withDigest(await page.screenshot({ type: 'png' }), sourceDigest(html));
		if (file.length > PICTURE.maxBytes)
			throw new Error(`the picture weighs ${file.length} bytes, more than ${PICTURE.maxBytes}`);
		return file;
	} finally {
		await page.close();
	}
}

async function main() {
	const { chromium } = require('playwright');
	const browser = await launchPreview(chromium);
	try {
		// All of them before any is written: one that does not fit leaves the others alone.
		const drawn = [];
		for (const { language } of PICTURES) drawn.push(await render(browser, language));
		const changed = !fs.existsSync(PICTURE.file) || !fs.readFileSync(PICTURE.file).equals(drawn[0]);
		PICTURES.forEach(({ file, source }, index) => {
			fs.writeFileSync(file, drawn[index]);
			console.log(`[OK] ${source}: ${SIZE.width} x ${SIZE.height}, ${drawn[index].length} bytes.`);
		});
		writePages();
		if (changed) console.log(UPLOAD);
	} finally {
		await browser.close();
	}
}

module.exports = { findMisfits, launchPreview, openPreview, render };

if (require.main === module)
	main().catch((error) => {
		console.error(error.message);
		process.exit(1);
	});
