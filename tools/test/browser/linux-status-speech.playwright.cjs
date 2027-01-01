// tools/test/browser/linux-status-speech.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Status Messages Of The Linux Windows
 * DESCRIPTION:
 * WebKitGTK tells the screen reader nothing when the text of a page changes, so
 * the Linux driver runs status_speech.js in every window and says itself what it
 * finds. These cases run that script in Chromium over small pages: what is news,
 * what is not, how much of a region is said and how urgently. The way to the
 * screen reader is proven by tests/hardware/desktop/run_status_speech.sh.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { chromium } = require('playwright');
const { abs } = require('../../lib/repo-paths.cjs');

const SCRIPT = fs.readFileSync(abs('ergoptia.shared', 'ui', 'status_speech.js'), 'utf8');
const HIDDEN = 'position:absolute;width:1px;height:1px;overflow:hidden';

/** Longer than the pause of the script and the later step of a case together, on a held clock. */
const LATER_MS = 1000;

/** Each case: its name, the page, what the page does, then what is said (« ! » when urgent). */
const CASES = [
	['a status that changes', '<p role="status"></p>', (p) => (p.textContent = 'Saved'), ['Saved']],
	['what the page opened with', '<p role="status">Ready</p>', () => {}, []],
	[
		'an error that appears',
		'<p role="alert" hidden>Wrong value</p>',
		(p) => (p.hidden = false),
		['!Wrong value']
	],
	['a message that leaves', '<p role="status">Saved</p>', (p) => (p.textContent = ''), []],
	['a hidden status', '<p role="status" hidden></p>', (p) => (p.textContent = 'Saved'), []],
	[
		'a status only screen readers find',
		`<p role="status" style="${HIDDEN}"></p>`,
		(p) => (p.textContent = 'Moved up'),
		['Moved up']
	],
	[
		'a region the page turned off',
		'<p role="status" aria-live="off"></p>',
		(p) => (p.textContent = 'x'),
		[]
	],
	[
		'a redraw with the same words',
		'<p role="status">12 results</p>',
		(p) => (p.textContent = '12 results'),
		[]
	],
	[
		'the same words, after the region was emptied',
		'<p role="status">Copied</p>',
		(p) => {
			p.textContent = '';
			p.textContent = 'Copied';
		},
		['Copied']
	],
	[
		'one message written in several steps',
		'<p role="status"></p>',
		(p) => {
			p.textContent = 'Copy';
			p.append(', ');
			p.append(document.createElement('b'));
			p.lastChild.textContent = '2';
		},
		['Copy, 2']
	],
	[
		'the whole of a status when a part changes',
		'<p role="status">Word <b>1</b> of 9</p>',
		(p) => (p.querySelector('b').textContent = '2'),
		['Word 2 of 9']
	],
	[
		'only what a list gains',
		'<ul aria-live="polite"><li>F</li></ul>',
		(p) => p.append(Object.assign(document.createElement('li'), { textContent: 'J' })),
		['J']
	],
	[
		'the parts hidden from screen readers',
		'<p role="status"></p>',
		(p) =>
			(p.innerHTML =
				'<i aria-hidden="true">★</i><span hidden>no</span><div>Saved</div><div>Reload</div>'),
		['Saved Reload']
	],
	[
		'the name of a picture',
		'<p role="status"></p>',
		(p) => (p.innerHTML = 'State: <span aria-label="on">●</span>'),
		['State: on']
	],
	[
		'an alert that comes with its words',
		'<div></div>',
		(p) => (p.innerHTML = '<p role="alert">Refused</p>'),
		['!Refused']
	],
	[
		'a status that comes with its words, then changes',
		'<div></div>',
		(p) => {
			p.innerHTML = '<p role="status">Ready</p>';
			setTimeout(() => (p.firstChild.textContent = 'Done'), 300);
		},
		['Done']
	],
	[
		'a status in a panel that opens',
		'<div style="display:none"><p role="status">Three files</p></div>',
		(p) => (p.style.display = 'block'),
		['Three files']
	]
];

async function main() {
	const browser = await chromium.launch();
	const failures = [];
	try {
		for (const [name, body, act, expected] of CASES) {
			const page = await browser.newPage();
			page.on('pageerror', (error) => failures.push(`${name}: ${error.message}`));
			await page.clock.install();
			await page.setContent(`<!doctype html><html lang="en"><body>${body}</body></html>`);
			await page.evaluate(() => {
				window.said = [];
				const postMessage = (raw) => {
					const { text, urgent } = JSON.parse(raw);
					window.said.push((urgent ? '!' : '') + text);
				};
				window.webkit = { messageHandlers: { status_speech: { postMessage } } };
			});
			await page.evaluate(SCRIPT);
			await page.locator('body > *').first().evaluate(act);
			await page.clock.runFor(LATER_MS);
			const said = await page.evaluate(() => window.said);
			try {
				assert.deepEqual(said, expected);
				console.log(`  ok ${name}`);
			} catch {
				failures.push(`${name}: said ${JSON.stringify(said)}, not ${JSON.stringify(expected)}`);
			}
			await page.close();
		}
	} finally {
		await browser.close();
	}
	for (const failure of failures) console.error(`  ✗ ${failure}`);
	if (failures.length) process.exit(1);
	console.log(`linux status messages: ${CASES.length} cases passed.`);
}

main();
