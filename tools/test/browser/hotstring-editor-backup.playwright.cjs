// tools/test/browser/hotstring-editor-backup.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Backup
 * DESCRIPTION:
 * Opens the real personal hotstring editor in Chromium (WebView2, Windows) and
 * WebKit (WKWebView and WebKitGTK, macOS and Linux) behind the fake host and
 * presses « Back up now »: the host receives `metrics.backup_now` once, and
 * every refusal the three hosts can send is said in words, never as its code.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { checkEditor, sent } = require('../lib/hotstring-editor-browser.cjs');

// What backup_job.lua and backup.ahk refuse with, and words only its sentence has.
const REFUSALS = [
	['no-backup-folder', /no folder is chosen yet.*Configuration › Keep a daily copy in a folder…/],
	['vault-locked', /vault is locked/],
	['copy-failed:ledger-not-sealed', /still being encrypted/],
	['copy-failed:already-running', /already running/],
	['copy-failed:words-not-ready', /words are still being read/],
	['copy-failed:state', /its date could not be saved/],
	['copy-failed:failed', /Nothing was copied into \/mnt\/\{menu\}/]
];

checkEditor('backup', async ({ openEditor, label }) => {
	const page = await openEditor();

	const button = page.locator('#backup-btn');
	const note = page.locator('#backup-note');
	const requests = async () => (await sent(page, 'metrics.backup_now')).length;
	const answer = (result) => page.evaluate((r) => window.metricsBackupResult(r), result);

	await button.focus();
	await page.keyboard.press('Enter');
	assert.equal(await note.textContent(), 'Copying…', `${label}: the press is answered`);
	assert.equal(await button.getAttribute('aria-disabled'), 'true');
	await page.keyboard.press('Enter');
	assert.equal(await requests(), 1, `${label}: one copy at a time`);
	assert.ok(
		await button.evaluate((element) => element === document.activeElement),
		`${label}: the focus stays on the button`
	);

	await answer({
		ok: true,
		folder: '/mnt/$&',
		reason: ''
	});
	assert.equal(await note.textContent(), 'The encrypted copy is in /mnt/$&.');
	await button.click();
	assert.equal(await requests(), 2, `${label}: an answer frees the button`);

	for (const [reason, words] of REFUSALS) {
		// Lua sends no folder when none is chosen.
		const folder = reason === 'no-backup-folder' ? undefined : '/mnt/{menu}';
		await answer({ ok: false, folder, reason });
		const text = await note.textContent();
		assert.match(text, words, `${label}: ${reason}`);
		assert.doesNotMatch(text, /copy-failed|no-backup-folder/, `${label}: ${reason} is in words`);
	}
});
