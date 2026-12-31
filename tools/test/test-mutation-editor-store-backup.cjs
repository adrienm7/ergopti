// tools/test/test-mutation-editor-store-backup.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Backup Button
 * DESCRIPTION:
 * « Back up now » on the real editor page: one request at a time, the button
 * back after an answer or after a silent host, each refusal said in words, and
 * a success that names the folder.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openEditor } = require('./lib/mutation-editor-store-page.cjs');

const MENU = '“Configuration › Keep a daily copy in a folder…”';
const note = (page) => page.byId('backup-note').textContent;
const busy = (page) => page.byId('backup-btn').getAttribute('aria-disabled');
const requests = (page) => page.sent('metrics.backup_now');
const ask = (page) => page.byId('backup-btn').click();
const answer = (page, result) => page.window.metricsBackupResult(result);
const refusal = (reason, folder = '/disk') => ({ ok: false, folder, reason });

// ====================================
// ====================================
// ======= 1/ One at a Time ===========
// ====================================
// ====================================

{
	const page = openEditor();
	assert.equal(note(page), '');
	ask(page);
	assert.deepEqual(requests(page), [{}], 'the request carries no data');
	assert.equal(busy(page), 'true');
	assert.equal(page.byId('backup-btn').disabled, false, 'the button keeps the keyboard focus');
	assert.equal(note(page), 'Copying…');
	ask(page);
	assert.equal(requests(page).length, 1, 'one request at a time');

	// A host that never answers gives the button back after 30 s.
	page.advance(29999);
	ask(page);
	assert.equal(requests(page).length, 1);
	page.advance(1);
	assert.equal(busy(page), 'false');
	ask(page);
	assert.equal(requests(page).length, 2);

	answer(page, { ok: true, folder: '/disk', reason: null });
	assert.equal(busy(page), 'false');
	assert.equal(note(page), 'The encrypted copy is in /disk.');
	// The answered request's delay must not release the next one.
	page.advance(10000);
	ask(page);
	assert.equal(requests(page).length, 3);
	page.advance(20000);
	assert.equal(busy(page), 'true');
	ask(page);
	assert.equal(requests(page).length, 3);
}

// ====================================
// ====================================
// ======= 2/ Refusals in Words =======
// ====================================
// ====================================

{
	const page = openEditor();
	const sentences = {
		'no-backup-folder': `Nothing was copied: no folder is chosen yet. The ${MENU} row chooses it.`,
		'vault-locked':
			'Nothing was copied: the statistics vault is locked. The statistics menu says how to open it.',
		'copy-failed:ledger-not-sealed':
			'Older statistics are still being encrypted. Try again in a few minutes.',
		'copy-failed:already-running': 'Another copy is already running. Try again in a moment.',
		'copy-failed:words-not-ready': 'The learned words are still being read. Try again in a moment.',
		'copy-failed:state':
			'The copy in /disk is complete, but its date could not be saved. The next daily copy will make it again.'
	};
	const failed = (folder = '/disk') =>
		`Nothing was copied into ${folder}. Check that the folder exists, is writable and has free space, then try again.`;
	for (const [reason, sentence] of Object.entries(sentences)) {
		ask(page);
		answer(page, refusal(reason));
		assert.equal(note(page), sentence, reason);
		assert.equal(busy(page), 'false', reason);
	}
	for (const reason of ['copy-failed:failed', 'copy-failed:', 'disk on fire', 'constructor']) {
		answer(page, refusal(reason));
		assert.equal(note(page), failed(), reason);
	}
	answer(page, { ok: false });
	assert.equal(note(page), failed(''));
	answer(page, refusal('copy-failed:x', '/{menu}/{folder}'));
	assert.equal(note(page), failed('/{menu}/{folder}'), 'a folder name is not filled in');

	const describe = page.window.LIBRARY_BACKUP.describe;
	assert.equal(describe({ ok: false, reason: 'copy-failed:y', folder: null }), failed(''));
}

// ====================================
// ====================================
// ======= 3/ Malformed Answers =======
// ====================================
// ====================================

{
	const page = openEditor();
	ask(page);
	const wrong = [undefined, null, {}, { ok: 'true' }];
	for (const result of wrong) {
		assert.throws(
			() => answer(page, result),
			(error) =>
				error.name === 'TypeError' &&
				error.message === 'metricsBackupResult needs { ok, folder, reason }',
			JSON.stringify(result)
		);
		assert.equal(note(page), 'Copying…', 'nothing false is said');
		assert.equal(busy(page), 'true');
	}
}

console.log('[OK] hotstring editor: a backup is asked once and its outcome said in words');
