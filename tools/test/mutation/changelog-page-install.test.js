// tools/test/mutation/changelog-page-install.test.js

/**
 * ==============================================================================
 * MODULE: Changelog Page Install Unit Tests
 * DESCRIPTION:
 * The Versions page's one-click install: what each row offers, the request it
 * posts, what blocks it and the line of every phase the host reports.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { loadPage, release } from './lib/changelog-dom.js';
import { INSTALL, installer, button, panel, showing, READY } from './lib/changelog-install.js';

test('a newer release installs, an older one goes back, the running one offers nothing', () => {
	const page = installer();
	assert.deepEqual(button(page), READY);
	assert.equal(page.display('install-note'), 'none');
	page.g.selectRelease(2);
	assert.deepEqual(button(page), { ...READY, text: 'Go back' });
	page.g.selectRelease(1);
	assert.deepEqual(button(page), { ...READY, shown: 'none' });
	assert.equal(page.display('install-note'), 'block');
	assert.equal(page.text('install-note'), 'You run it');
	page.g.requestInstall();
	assert.deepEqual(page.take(), []);
});

test('a source run installs any release', () => {
	const page = installer({ __installed_version: 'local' });
	assert.deepEqual(button(page), READY);
});

test('no announced build offers no install', () => {
	for (const installed of [undefined, '', 3]) {
		const page = installer({ __installed_version: installed });
		assert.equal(button(page).shown, 'none');
		assert.equal(page.display('install-note'), 'none');
		page.g.requestInstall();
		assert.deepEqual(page.take(), []);
	}
});

test('without a catalogue the button and the note stay empty', () => {
	const page = installer({}, { strings: {} });
	assert.equal(page.text('btn-install'), '');
	page.g.selectRelease(1);
	assert.equal(page.text('install-note'), '');
	assert.equal(page.display('install-note'), 'none');
});

test('nothing selected installs nothing', () => {
	const page = loadPage({ globals: { __installed_version: '2.0.0' } });
	page.take();
	page.g.requestInstall();
	assert.deepEqual(page.take(), []);
	assert.equal(button(page).shown, 'none');
	assert.equal(page.display('install-note'), 'none');
	assert.deepEqual(panel(page), {
		panel: 'none',
		failed: false,
		text: '',
		status: '',
		bar: null,
		retry: 'none',
		restart: 'none',
		restartDisabled: false
	});
});

test('the click posts the one request and follows it', () => {
	const page = installer();
	page.$('btn-install').click();
	assert.deepEqual(page.take(), [INSTALL('v3.0.0')]);
	assert.deepEqual(panel(page), showing('backup v3.0.0 []'));
	assert.equal(button(page).disabled, true);
	page.g.requestInstall();
	assert.deepEqual(page.take(), []);
});

test('a build that cannot install says why and posts nothing', () => {
	const key = 'changelog_window.install_blocked_source_run';
	const page = installer({ __install_blocked_key: key });
	assert.deepEqual(button(page), { ...READY, disabled: true, title: 'source run' });
	assert.equal(page.text('install-note'), 'source run');
	assert.equal(page.display('install-note'), 'block');
	page.g.requestInstall();
	assert.deepEqual(page.take(), []);
	page.g._i18n_strings = {};
	page.g.selectRelease(0);
	assert.equal(page.$('btn-install').title, '');
	assert.equal(page.text('install-note'), '');
});

test('only a key of the blocked family is looked up', () => {
	const bad = [
		'x.changelog_window.install_blocked_source_run',
		'changelog_window.install_blocked_source_run9',
		['changelog_window.install_blocked_source_run']
	];
	for (const key of bad) {
		assert.deepEqual(button(installer({ __install_blocked_key: key })), READY, String(key));
	}
});

test('a release this system cannot run is greyed with what it needs', () => {
	const page = loadPage({
		globals: { __installed_version: '1.0.0', __running_system: { name: 'macOS', version: '13' } }
	});
	const body = 'Minimum system: macOS 14';
	page.g.injectReleases([release('v3.0.0', { body })], 'main');
	page.take();
	assert.deepEqual(button(page), { ...READY, disabled: true, title: 'v3.0.0 needs macOS 14' });
	page.g.requestInstall();
	assert.deepEqual(page.take(), []);
	page.g.setInstallContext({ system: { name: 'macOS', version: '15' } });
	assert.deepEqual(button(page), READY);
	page.g.setInstallContext({ system: 'macOS' });
	assert.deepEqual(button(page), READY, 'only an object replaces the system');
	page.g.setInstallContext({ system: { name: 'macOS', version: '13' } });
	page.g._i18n_strings = {};
	page.g.selectRelease(0);
	assert.equal(page.$('btn-install').title, '');
	assert.equal(page.text('install-note'), '');
});

test('each phase the host reports has its line', () => {
	const phases = [
		['backing_up', 'backup v3.0.0 []'],
		['downloading', 'download v3.0.0 []'],
		['installing', 'installing v3.0.0 []'],
		['restarting', 'restarting v3.0.0 []'],
		['handed_off', 'handed v3.0.0 []']
	];
	const page = installer();
	for (const [phase, text] of phases) {
		page.g.setInstallProgress({ tag: 'v3.0.0', phase });
		assert.deepEqual(panel(page), showing(text), phase);
		assert.equal(button(page).disabled, phase !== 'handed_off', phase);
	}
});

test('a failure names its reason, keeps the backup and offers a retry', () => {
	const page = installer();
	page.g.setInstallProgress({ tag: 'v3.0.0', phase: 'failed' });
	const expected = { failed: true, retry: '' };
	assert.deepEqual(panel(page), showing('unexpected v3.0.0 v3.0.0 []', expected));
	assert.equal(button(page).disabled, false);
	page.g.setInstallProgress({
		tag: 'v3.0.0',
		phase: 'failed',
		reason_key: 'changelog_window.install_error_disk_full',
		backup_path: '/b'
	});
	assert.deepEqual(panel(page), showing('disk full for v3.0.0 kept /b /b', expected));
	for (const key of [
		'x.changelog_window.install_error_disk_full',
		'changelog_window.install_error_disk_full9'
	]) {
		page.g.setInstallProgress({ tag: 'v3.0.0', phase: 'failed', reason_key: key });
		assert.equal(page.text('install-text'), 'unexpected v3.0.0 v3.0.0 []', key);
	}
});

test('the status is written for the screen reader only when it changes', () => {
	const page = installer();
	page.g.setInstallProgress({ tag: 'v3.0.0', phase: 'installing' });
	const writes = page.$('install-status').textWrites;
	page.g.selectRelease(2);
	assert.equal(page.$('install-status').textWrites, writes);
	page.g.setInstallProgress({ tag: 'v3.0.0', phase: 'restarting' });
	assert.equal(page.$('install-status').textWrites, writes + 1);
});

test('a malformed phase message is ignored', () => {
	const page = installer();
	for (const message of [
		null,
		'failed',
		Object.assign(() => {}, { tag: 'v3', phase: 'failed' }),
		{ phase: 'failed' },
		{ tag: '', phase: 'failed' },
		{ tag: 'v3', phase: 'nope' }
	]) {
		page.g.setInstallProgress(message);
		assert.equal(page.display('install-panel'), 'none');
	}
});
