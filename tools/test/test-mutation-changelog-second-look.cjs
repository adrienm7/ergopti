// tools/test/test-mutation-changelog-second-look.cjs

/**
 * ==============================================================================
 * MODULE: Versions Window Carried State Tests
 * DESCRIPTION:
 * What the Versions window must not carry from one action into the next: the
 * backup path of a failed restore into a new attempt, and a sentence for the
 * install note when the catalogue has none.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { loadPage, release, STRINGS } = require('./mutation/lib/changelog-dom.js');

const BACKUP = { id: 'b1', created_at: '2026-03-05T12:30:00Z', tag: 'v0.9.0' };

test('a restore asked again does not show the path of the failed attempt', () => {
	const page = loadPage({
		globals: { __restorable_backup: BACKUP },
		strings: { ...STRINGS, 'changelog_window.restore_running': 'Restoring[{path}]' }
	});
	page.g.setRestoreProgress({ phase: 'failed', backup_path: '/kept/backup' });
	page.g.requestRestore();
	assert.equal(page.text('restore-text'), 'Restoring[]');
});

test('a catalogue without the note sentences leaves the note empty and hidden', () => {
	const strings = { ...STRINGS };
	delete strings['changelog_window.installed_note'];
	delete strings['changelog_window.install_handoff_note'];
	for (const [installed, fromFeed] of [
		['2.0.0', false],
		['1.0.0', true]
	]) {
		const page = loadPage({
			strings,
			globals: { __installed_version: installed, __feed_install_handoff: true }
		});
		page.g.injectReleases([release('v2.0.0')], 'main', false, fromFeed);
		assert.equal(page.text('install-note'), '', installed);
		assert.equal(page.display('install-note'), 'none', installed);
	}
});
