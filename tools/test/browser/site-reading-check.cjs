// tools/test/browser/site-reading-check.cjs

/**
 * ==============================================================================
 * MODULE: Site Reading Self-Check
 * DESCRIPTION:
 * Proves, in the browser of the scan, that the line length of site-reading.cjs
 * is the reader's: a word hyphenated at a line end once counted on both lines
 * at once, so a line of 79 characters was refused as 86. Proves too that the
 * measure leaves closed panels alone: it read the style of the 100 000 elements
 * the Comparer keeps in its own, on each view, and its walk ran out of time.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { measureReading, optionsFor } = require('./site-reading.cjs');

/** The width of the sample's column, in characters of a fixed-width font. */
const COLUMN = 40;
/** Its first line ends inside the long word, at the soft hyphen. */
const SAMPLE = `<!doctype html><title>Lines</title><main><p lang="en" style="font: 16px monospace; inline-size: ${COLUMN}ch; hyphens: manual">The words of this line stop before type&shy;writers and the text goes on below it.</p></main>`;
/** A line cut by its box, on the page and in a closed panel. */
const CUT = '<p style="overflow: hidden; inline-size: 3ch; white-space: nowrap">A line cut</p>';
const PANELS = `<!doctype html><title>Panels</title><main id="open">${CUT}</main><section id="closed" style="display: none">${CUT.repeat(3)}</section>`;

/**
 * Checks the line count before the scan trusts it.
 * @param {import('playwright').Browser} browser The browser of the scan.
 * @returns {Promise<void>}
 */
async function checkLineCount(browser) {
	const page = await browser.newPage();
	try {
		await page.setContent(SAMPLE);
		const longLines = async (maxLine) => {
			const options = {
				...optionsFor('default'),
				checks: ['line-length'],
				maxLine,
				minMeasured: 1
			};
			return (await page.evaluate(measureReading, options))['line-length'];
		};
		assert.deepEqual(await longLines(COLUMN), [], 'a hyphenated word counts on both its lines');
		assert.equal((await longLines(COLUMN - 5)).length, 1, 'a line longer than the limit is missed');
	} finally {
		await page.close();
	}
}

/**
 * Checks that the measure finds what is shown and asks nothing of a closed panel.
 * @param {import('playwright').Browser} browser The browser of the scan.
 * @returns {Promise<void>}
 */
async function checkClosedPanels(browser) {
	const page = await browser.newPage();
	try {
		await page.setContent(PANELS);
		await page.evaluate(() => {
			const read = window.getComputedStyle;
			window.readInside = 0;
			window.getComputedStyle = (element, ...rest) => {
				if (element.parentElement?.closest('#closed')) window.readInside++;
				return read.call(window, element, ...rest);
			};
		});
		const options = { ...optionsFor('zoom'), checks: ['text-clipped', 'text-overlap', 'reflow'] };
		const found = await page.evaluate(measureReading, options);
		assert.equal(found['text-clipped'].length, 1, 'only the line that is shown is reported');
		assert.equal(await page.evaluate(() => window.readInside), 0, 'a closed panel is measured');
	} finally {
		await page.close();
	}
}

module.exports = Object.freeze({ checkClosedPanels, checkLineCount });
