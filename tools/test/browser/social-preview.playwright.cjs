// tools/test/browser/social-preview.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Social Preview Fit Test
 * DESCRIPTION:
 * Draws the social preview page in Chromium and checks that everything on it
 * fits: no word cut, broken over two lines, out of its card, touching another
 * or too near an edge. Each of those is planted once, so a check that sees
 * nothing fails here.
 *
 * USAGE: npm run test:browser:social-preview
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { chromium } = require('playwright');

const paths = require('#paths');
const { pageHtml } = require(paths.abs('tools', 'social-preview', 'page.cjs'));
const { LANGUAGES } = require(paths.abs('tools', 'social-preview', 'languages.cjs'));
const { findMisfits, launchPreview, openPreview, render } = require(
	paths.abs('tools', 'social-preview', 'render.cjs')
);

/** What is broken on purpose, by one text or style, and what must be said of it. */
const PLANTED = [
	['a title too wide', 'h1', { text: 'Type like magic, everywhere you go.' }, /edge/],
	[
		'a promise too long',
		'.promise',
		{ text: 'French, English, German & Spanish layout' },
		/leaves its card/
	],
	['a feature too long', '.group li span', { text: 'Perfect hand alternation' }, /overlap/],
	['two examples that touch', '.typed', { style: 'margin-right:-2rem' }, /overlap/],
	['a title pushed on the cards', '.title', { style: 'margin-bottom:-3rem' }, /covers the title/],
	['cards pushed down', '.cards', { style: 'margin-top:4rem' }, /edge/],
	['a row of another height', '.lab li', { style: 'height:3rem' }, /not the same/],
	[
		'hands without a gap',
		'.keyboard',
		{ style: 'column-gap:0;grid-template-columns:repeat(5,1fr) 0 repeat(6,1fr)' },
		/not set apart/
	],
	['a last line on the cards', '.footer', { style: 'bottom:4em' }, /line under the cards/],
	['a last line at the edge', '.footer', { style: 'bottom:0' }, /line under the cards/],
	['a logo too near the edge', '.text', { style: 'top:0' }, /edge/]
];

(async () => {
	const browser = await launchPreview(chromium);
	try {
		// The render refuses a picture that does not fit or is too heavy.
		for (const language of LANGUAGES) await render(browser, language);
		const html = await pageHtml();
		for (const [what, selector, change, said] of PLANTED) {
			const page = await openPreview(browser, html);
			await page.evaluate(
				([target, { text, style }]) => {
					const element = document.querySelector(target);
					if (text) element.textContent = text;
					if (style) element.style.cssText = style;
				},
				[selector, change]
			);
			const found = await findMisfits(page);
			assert.match(found.join('\n') || 'nothing', said, `${what} is seen`);
			await page.close();
		}
		console.log('[OK] Social preview: everything fits, and each planted misfit is seen.');
	} finally {
		await browser.close();
	}
})().catch((error) => {
	console.error(error.message);
	process.exit(1);
});
