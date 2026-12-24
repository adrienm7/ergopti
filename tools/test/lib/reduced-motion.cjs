// tools/test/lib/reduced-motion.cjs

/**
 * ==============================================================================
 * MODULE: Reduced Motion Colour Check
 * DESCRIPTION:
 * Under reduced motion a block that takes another hue shows it at once, down to
 * its deepest text. A duration of 0.01 ms on every element did not: an element
 * inherits the new colour only once the transition of its parent has ended, so
 * a table inside a drawing kept white text on a light ground for several frames,
 * and an accessibility scan met it one run in two.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT } = require('#paths');

/** Deeper than the values table of an answer drawing. */
const DEPTH = 12;

/**
 * Asserts that a stylesheet lets no colour lag behind, with the setting of the
 * system and with the one of the page.
 * @param {object} browser A Playwright browser.
 * @param {string} stylesheet Repo-relative path of a .css file.
 */
async function assertInstantColours(browser, stylesheet) {
	const css = fs.readFileSync(path.join(REPO_ROOT, stylesheet), 'utf8');
	for (const setting of ['system', 'page']) {
		const page = await browser.newPage({
			reducedMotion: setting === 'system' ? 'reduce' : 'no-preference'
		});
		try {
			await page.setContent(
				`<html lang="en"><body><div id="block">${'<div>'.repeat(DEPTH)}<p id="deepest">Text</p></div></body></html>`
			);
			await page.addStyleTag({ content: css });
			const lag = await page.evaluate(async (byPage) => {
				if (byPage) document.documentElement.dataset.a11yMotion = 'reduce';
				const [block, deepest] = ['block', 'deepest'].map((id) => document.getElementById(id));
				block.style.color = 'rgb(255, 255, 255)';
				await new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve)));
				await Promise.all(document.getAnimations().map(({ finished }) => finished));
				block.style.color = 'rgb(0, 0, 0)';
				return {
					colour: getComputedStyle(deepest).color,
					started: document.getAnimations().length
				};
			}, setting === 'page');
			assert.deepEqual(
				lag,
				{ colour: 'rgb(0, 0, 0)', started: 0 },
				`${stylesheet}: a colour changes at once with the reduced motion of the ${setting}`
			);
		} finally {
			await page.close();
		}
	}
}

module.exports = { assertInstantColours };
