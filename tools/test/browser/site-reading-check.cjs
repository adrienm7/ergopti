// tools/test/browser/site-reading-check.cjs

/**
 * ==============================================================================
 * MODULE: Site Reading Self-Check
 * DESCRIPTION:
 * Proves, in the browser of the scan, that the line length of site-reading.cjs
 * is the reader's: a word hyphenated at a line end once counted on both lines
 * at once, so a line of 79 characters was refused as 86.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { measureReading, optionsFor } = require('./site-reading.cjs');

/** The width of the sample's column, in characters of a fixed-width font. */
const COLUMN = 40;
/** Its first line ends inside the long word, at the soft hyphen. */
const SAMPLE = `<!doctype html><title>Lines</title><main><p lang="en" style="font: 16px monospace; inline-size: ${COLUMN}ch; hyphens: manual">The words of this line stop before type&shy;writers and the text goes on below it.</p></main>`;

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

module.exports = Object.freeze({ checkLineCount });
