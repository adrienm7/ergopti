// tools/maintainer/windows-live-checks-browsers.cjs

/**
 * ==============================================================================
 * MODULE: Windows Live Checks, browsers
 * DESCRIPTION:
 * What the driver makes of the windows of the real Chrome and Edge: nothing typed in a
 * private one is recorded, and an ordinary one is not mistaken for it.
 *
 * FEATURES & RATIONALE:
 * 1. Chrome titles a page of a private window as in any other window. Only the real
 *    browser can say whether the name it gives to screen readers holds its mark.
 * 2. The page is opened by the command line, so the blank private tab, the other sign,
 *    cannot answer for the name. It has a row of its own.
 * 3. Two languages for each browser: the mark is translated.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const { pathToFileURL } = require('url');
const {
	bootWithMetrics,
	fail,
	fields,
	notExecuted,
	pass
} = require('./windows-live-checks-steps.cjs');

const PAGE_TITLE = 'Window check';
const PAGE = `<!doctype html><meta charset="utf-8"><title>${PAGE_TITLE}</title><textarea autofocus></textarea>\n`;
const COMMAND_TIMEOUT_MS = 180000;

const BROWSERS = [
	{
		name: 'Chrome',
		program: ['Google', 'Chrome', 'Application', 'chrome.exe'],
		option: '--incognito',
		languages: ['en-US', 'de']
	},
	{
		name: 'Edge',
		program: ['Microsoft', 'Edge', 'Application', 'msedge.exe'],
		option: '--inprivate',
		languages: ['en-US', 'fr']
	}
];

/** Where a browser is installed, or undefined. */
const installed = (parts) =>
	[process.env.ProgramFiles, process.env['ProgramFiles(x86)']]
		.filter(Boolean)
		.map((folder) => path.join(folder, ...parts))
		.find((file) => fs.existsSync(file));

/**
 * What is wrong with one window, or null.
 * @param {{private: boolean, blank: boolean}} window
 * @param {Object<string, string>} got The fields of the driver's answer.
 * @returns {string|null}
 */
function problemOf(window, got) {
	if (!window.private) return got.filtered === '0' ? null : 'an ordinary window is not recorded';
	if (got.leaked !== '0') return 'a key would have been recorded';
	return got.filtered === '1' ? null : 'the private window is not recognized';
}

/** @type {{id: string, title: string, run: (context: object) => Promise<object>}[]} */
const CHECKS = BROWSERS.map((browser) => ({
	id: `private-windows-${browser.name.toLowerCase()}`,
	title: `The private windows of ${browser.name} are not recorded, its ordinary ones are`,
	async run(context) {
		const program = installed(browser.program);
		if (!program) return notExecuted(`${browser.name} is not installed`);
		const { session } = await bootWithMetrics(context, browser.name.toLowerCase());
		const page = path.join(session.root, 'page.html');
		fs.writeFileSync(page, PAGE);
		const problems = [];
		const seen = [];
		for (const language of browser.languages)
			for (const window of [
				{ label: 'an ordinary page', private: false, blank: false },
				{ label: 'a private page', private: true, blank: false },
				{ label: 'a blank private tab', private: true, blank: true }
			]) {
				const profile = path.join(session.root, `profile-${seen.length}`);
				const answer = await session.run(
					'browser_window',
					[
						program,
						profile,
						language,
						window.private ? browser.option : '-',
						window.blank ? '-' : pathToFileURL(page).href,
						PAGE_TITLE
					],
					COMMAND_TIMEOUT_MS
				);
				const label = `${language}, ${window.label}`;
				seen.push(`${label}: ${answer}`);
				const problem = problemOf(window, fields(answer));
				if (problem) problems.push(`${label}: ${problem} (${answer})`);
			}
		const errors = session.loggedErrors();
		if (errors.length > 0) problems.push(`the log holds an error: ${errors[0]}`);
		return problems.length > 0 ? fail(problems.join('; ')) : pass(seen.join('; '));
	}
}));

module.exports = { CHECKS };
