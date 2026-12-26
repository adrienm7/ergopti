// tools/test/test-mutation-editor-store-backup.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Backup Button
 * DESCRIPTION:
 * « Back up now » on the real editor page: one request at a time, the button
 * back after an answer or after a silent host, each refusal said in words, and
 * a success that names the folder and the number of files.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openEditor } = require('./lib/mutation-editor-store-page.cjs');

const MENU = '“📊 Metrics › Keep a copy of my statistics in…”';
const note = (page) => page.byId('backup-note').textContent;
const busy = (page) => page.byId('backup-btn').getAttribute('aria-disabled');
const requests = (page) => page.sent('metrics.backup_now');
const ask = (page) => page.byId('backup-btn').click();
const answer = (page, result) => page.window.metricsBackupResult(result);
const refusal = (reason, folder = '/disk') => ({ ok: false, folder, copied: null, reason });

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

	answer(page, { ok: true, folder: '/disk', copied: ['a', 'b', 'c'], reason: null });
	assert.equal(busy(page), 'false');
	assert.equal(
		note(page),
		'The statistics and the personal hotstrings were copied into /disk. Files: 3.'
	);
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
		'no-backup-folder': `Nothing was copied: no folder is chosen yet. The ${MENU} row of the statistics menu chooses it.`,
		'vault-locked': `Nothing was copied: the statistics vault is locked. The ${MENU} row of the statistics menu says how to open it.`,
		'copy-failed:ledger-not-sealed':
			'Older statistics are still being encrypted. Try again in a few minutes.',
		'copy-failed:already-running': 'Another copy is already running. Try again in a moment.',
		'copy-failed:folder':
			'Nothing was copied: the folder /disk was not found. Is its drive connected?',
		'copy-failed:same-folder': `The folder /disk is the settings folder itself, which cannot receive its own copy. The ${MENU} row of the statistics menu chooses another one.`,
		'copy-failed:state':
			'The copy in /disk is complete, but its date could not be saved. The next daily copy will make it again.',
		'copy-failed:interrupted':
			'The copy into /disk stopped before its end. Try again; the logs give the reason.'
	};
	const failed = (detail, folder = '/disk') =>
		`${detail} could not be copied into ${folder}. Check that the folder is writable and has free space, then try again.`;
	for (const [reason, sentence] of Object.entries(sentences)) {
		ask(page);
		answer(page, refusal(reason));
		assert.equal(note(page), sentence, reason);
		assert.equal(busy(page), 'false', reason);
	}
	answer(page, refusal('copy-failed:data.sql'));
	assert.equal(note(page), failed('data.sql'), 'the file is named');
	answer(page, refusal('copy-failed:copy-failed:x'));
	assert.equal(note(page), failed('copy-failed:x'));
	answer(page, refusal('disk on fire'));
	assert.equal(note(page), failed('disk on fire'));
	answer(page, refusal('constructor'));
	assert.equal(note(page), failed('constructor'));
	answer(page, { ok: false });
	assert.equal(note(page), failed('', ''));
	answer(page, refusal('copy-failed:x', '/{menu}/{count}'));
	assert.equal(note(page), failed('x', '/{menu}/{count}'), 'a folder name is not filled in');
	answer(page, { ok: true, folder: '/d', copied: [] });
	assert.equal(
		note(page),
		'The statistics and the personal hotstrings were copied into /d. Files: 0.'
	);

	const describe = page.window.LIBRARY_BACKUP.describe;
	assert.equal(describe({ ok: false, reason: 'copy-failed:y', folder: null }), failed('y', ''));
}

// ====================================
// ====================================
// ======= 3/ Malformed Answers =======
// ====================================
// ====================================

{
	const page = openEditor();
	ask(page);
	const wrong = [
		undefined,
		null,
		{},
		{ ok: 'true', copied: [] },
		{ ok: true },
		{ ok: true, copied: 3 }
	];
	for (const result of wrong) {
		assert.throws(
			() => answer(page, result),
			(error) =>
				error.name === 'TypeError' &&
				error.message === 'metricsBackupResult needs { ok, folder, copied, reason }',
			JSON.stringify(result)
		);
		assert.equal(note(page), 'Copying…', 'nothing false is said');
		assert.equal(busy(page), 'true');
	}
}

console.log('[OK] hotstring editor: a backup is asked once and its outcome said in words');
