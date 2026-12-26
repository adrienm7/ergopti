// tools/test/browser/studio-tab-restore.cjs

/**
 * ==============================================================================
 * MODULE: Studio Tab Restore
 * DESCRIPTION:
 * « Every tab is saved » must be true when the Studio says it: a page that goes
 * away right after it comes back with the same tab shown. Two early promises
 * broke this on a busy machine (CI run 51342975035): the store answered before
 * its write was committed, and a save that ended said « saved » while a newer
 * change still waited for its delay.
 *
 * The test holds the store's answer until it asks for it, so no step depends on
 * how fast the host is.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { fillCatalogue } = require('../../lib/product/products.cjs');
const { shared } = require('../../lib/paths.cjs');

/** Runs in the page: keeps the end of each write until it is released. */
function holdWrites() {
	const waiting = [];
	const gate = { holding: false, committed: 0 };
	gate.release = () => {
		gate.holding = false;
		for (const answer of waiting.splice(0)) answer();
	};
	window.__writes = gate;
	// A crash gives no last save.
	const listen = window.addEventListener.bind(window);
	window.addEventListener = (type, ...rest) => {
		if (type !== 'pagehide') listen(type, ...rest);
	};
	const open = IDBDatabase.prototype.transaction;
	IDBDatabase.prototype.transaction = function (names, mode, ...rest) {
		const transaction = open.call(this, names, mode, ...rest);
		if (mode !== 'readwrite') return transaction;
		transaction.addEventListener('complete', () => {
			gate.committed += 1;
		});
		Object.defineProperty(transaction, 'oncomplete', {
			set(answer) {
				transaction.addEventListener('complete', (event) => {
					if (gate.holding) waiting.push(() => answer.call(transaction, event));
					else answer.call(transaction, event);
				});
			}
		});
		return transaction;
	};
}

/** The English start of the two statuses. */
function statusTexts() {
	const file = shared('core', 'i18n', 'data', 'locales', 'en.json');
	const strings = fillCatalogue(JSON.parse(fs.readFileSync(file, 'utf8')));
	return {
		saving: strings['layout_editor.tabs.autosave.saving'],
		saved: strings['layout_editor.tabs.autosave.saved']
	};
}

/**
 * The tab shown last comes back, and « saved » is said only once it is true.
 * @param {import('playwright').Browser} browser
 * @param {string} origin
 */
async function exerciseTabRestore(browser, origin) {
	const says = statusTexts();
	const context = await browser.newContext({ viewport: { width: 1280, height: 900 } });
	await context.addInitScript(holdWrites);
	const page = await context.newPage();
	const status = () => page.textContent('#le-autosave');
	const settled = () =>
		page.waitForFunction(
			(text) => document.querySelector('#le-autosave')?.textContent.startsWith(text),
			says.saved
		);
	await page.goto(`${origin}/ui/layout_editor/index.html?lang=en`);
	await page.waitForSelector('#le-board');
	await settled();
	await page.click('#le-tab-add');
	await page.click('#le-start [data-start="qwerty"]');
	await page.waitForSelector('#le-start', { state: 'detached' });
	await settled();

	// The write is committed, and its answer has not reached the page yet.
	const before = await page.evaluate(() => {
		window.__writes.holding = true;
		return window.__writes.committed;
	});
	await page.click('#le-layout-tabs [data-tab="0"]');
	await page.waitForFunction((count) => window.__writes.committed > count, before);
	assert.ok((await status()).startsWith(says.saving), 'a write is « saved » once it is committed');

	// The other tab is shown just before that write answers.
	const said = await page.evaluate(async () => {
		document.querySelector('#le-layout-tabs [data-tab="1"]').click();
		window.__writes.release();
		// The answer runs in promise turns, before the next task
		await new Promise((resolve) => setTimeout(resolve, 0));
		return document.querySelector('#le-autosave').textContent;
	});
	assert.ok(said.startsWith(says.saving), 'a change that waits for its save is not « saved »');

	await settled();
	await page.reload();
	await page.waitForSelector('#le-board');
	await settled();
	assert.equal(
		await page.getAttribute('#le-layout-tabs [data-tab="1"]', 'aria-current'),
		'true',
		'the tab shown last comes back'
	);
	await context.close();
}

module.exports = { exerciseTabRestore };
