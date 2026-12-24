// tools/test/lib/measured-fonts.cjs

/**
 * ==============================================================================
 * MODULE: Measured Fonts
 * DESCRIPTION:
 * Gives a headless browser one set of fonts whatever Linux host runs it. The
 * app windows are drawn in the system's own font: Inter on one host, DejaVu
 * on another, so a measure of where a line ends would find
 * other defects on a developer's container than on a hosted runner.
 *
 * FEATURES & RATIONALE:
 * 1. A private fontconfig file lists only what Playwright installs with its
 *    browsers on every Linux host: Liberation, whose sans-serif has the widths
 *    of Arial, FreeFont for the symbols it lacks, and the colour emoji.
 * 2. fontconfig exists on Linux only: another host measures with its own
 *    fonts, and the committed lists are written on Linux.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

/** Where Ubuntu puts the fonts of Playwright's own dependencies. */
const FOLDERS = Object.freeze(
	['liberation', 'freefont', 'noto'].map((name) => '/usr/share/fonts/truetype/' + name)
);
const DEFAULT_FAMILY = 'Liberation Sans';
/** The families a page may ask for, by the one that answers. */
const ANSWERS = Object.freeze({
	[DEFAULT_FAMILY]: [
		'sans-serif',
		'sans',
		'system-ui',
		'-apple-system',
		'BlinkMacSystemFont',
		'SF Pro Text',
		'Helvetica Neue',
		'Helvetica',
		'Segoe UI',
		'Arial'
	],
	'Liberation Mono': [
		'monospace',
		'ui-monospace',
		'SF Mono',
		'SFMono-Regular',
		'Menlo',
		'Fira Mono',
		'Cascadia Mono',
		'Consolas'
	],
	'Liberation Serif': ['serif', 'Georgia', 'Times New Roman']
});

const matchOf = (asked, answer) =>
	`<match target="pattern"><test name="family"><string>${asked}</string></test>` +
	`<edit name="family" mode="assign" binding="strong"><string>${answer}</string></edit></match>`;

/**
 * Runs something with the environment a browser needs to measure with these fonts.
 * @param {function(Object<string, string>|undefined): Promise<*>} use - Receives
 *   the environment to launch the browser with, undefined for the host's own.
 * @returns {Promise<*>} What it returns.
 */
async function withMeasuredFonts(use) {
	if (process.platform !== 'linux') return use(undefined);
	for (const folder of FOLDERS)
		assert.ok(fs.existsSync(folder), "Missing fonts, install Playwright's dependencies: " + folder);
	const own = fs.mkdtempSync(path.join(os.tmpdir(), 'measured-fonts-'));
	try {
		const file = path.join(own, 'fonts.conf');
		const lines = [
			'<?xml version="1.0"?>',
			'<!DOCTYPE fontconfig SYSTEM "fonts.dtd">',
			'<fontconfig>',
			...FOLDERS.map((folder) => `<dir>${folder}</dir>`),
			`<cachedir>${path.join(own, 'cache')}</cachedir>`,
			...Object.entries(ANSWERS).flatMap(([answer, asked]) =>
				asked.map((family) => matchOf(family, answer))
			),
			// What no family above answers, system-ui among it: Chromium asks for the
			// host's default font without naming one.
			`<match target="pattern"><edit name="family" mode="append_last"><string>${DEFAULT_FAMILY}</string></edit></match>`,
			'</fontconfig>'
		];
		fs.writeFileSync(file, lines.join('\n') + '\n');
		return await use({ ...process.env, FONTCONFIG_FILE: file });
	} finally {
		fs.rmSync(own, { recursive: true, force: true });
	}
}

/**
 * Fails unless every family a page may ask for is drawn in the one meant for
 * it: « system-ui » once fell to a serif font, and a site measured in it looks
 * measured all the same.
 * @param {object} browser - A browser launched with these fonts.
 */
async function proveFonts(browser) {
	if (process.platform !== 'linux') return;
	const page = await browser.newPage();
	try {
		const wrong = await page.evaluate((answers) => {
			const pen = document.createElement('canvas').getContext('2d');
			const width = (family) => {
				pen.font = `100px ${family}`;
				return pen.measureText('Raccourcis, 1234 mots par minute').width;
			};
			const generic = /^(sans-serif|serif|monospace|system-ui|ui-monospace)$/;
			return Object.entries(answers).flatMap(([answer, asked]) =>
				asked.filter(
					(family) => width(generic.test(family) ? family : `"${family}"`) !== width(`"${answer}"`)
				)
			);
		}, ANSWERS);
		assert.deepEqual(wrong, [], 'Families drawn in another font than the measured one');
	} finally {
		await page.close();
	}
}

module.exports = { proveFonts, withMeasuredFonts };
