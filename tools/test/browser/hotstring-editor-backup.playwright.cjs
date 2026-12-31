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
	['no-backup-folder', /no folder is chosen yet.*Metrics › Keep a copy of my statistics in…/],
	['vault-locked', /vault is locked.*Metrics › Keep a copy of my statistics in…/],
	['copy-failed:ledger-not-sealed', /still being encrypted/],
	['copy-failed:already-running', /already running/],
	['copy-failed:folder', /folder \/mnt\/\{menu\} was not found/],
	['copy-failed:same-folder', /settings folder itself/],
	['copy-failed:state', /its date could not be saved/],
	['copy-failed:interrupted', /stopped before its end/],
	['copy-failed:hotstrings/$&.toml', /hotstrings\/\$&\.toml could not be copied/]
];

checkEditor('backup', async ({ openEditor, label }) => {
	const page = await openEditor();

	const button = page.locator('#backup-btn');
	const note = page.locator('#backup-note');
	const requests = async () => (await sent(page, 'metrics.backup_now')).length;
	const answer = (result) => page.evaluate((r) => window.metricsBackupResult(r), result);

	// The button lies in the bar's menu, which each choice closes.
	const press = async () => {
		await page.focus('#more-btn');
		await page.keyboard.press('Enter');
		await button.focus();
		await page.keyboard.press('Enter');
	};

	await press();
	assert.equal(await note.textContent(), 'Copying…', `${label}: the press is answered`);
	assert.equal(await button.getAttribute('aria-disabled'), 'true');
	await press();
	assert.equal(await requests(), 1, `${label}: one copy at a time`);
	assert.ok(
		await page.evaluate(() => document.activeElement.id === 'more-btn'),
		`${label}: the focus goes back to the menu's button`
	);

	await answer({
		ok: true,
		folder: '/mnt/$&',
		copied: ['metrics/vault.key', 'a.toml'],
		reason: ''
	});
	assert.equal(
		await note.textContent(),
		'The statistics and the personal hotstrings were copied into /mnt/$&. Files: 2.'
	);
	await press();
	assert.equal(await requests(), 2, `${label}: an answer frees the button`);

	for (const [reason, words] of REFUSALS) {
		// Lua sends no folder when none is chosen, and an empty list as an object.
		const folder = reason === 'no-backup-folder' ? undefined : '/mnt/{menu}';
		await answer({ ok: false, folder, copied: {}, reason });
		const text = await note.textContent();
		assert.match(text, words, `${label}: ${reason}`);
		assert.doesNotMatch(text, /copy-failed|no-backup-folder/, `${label}: ${reason} is in words`);
	}
});
