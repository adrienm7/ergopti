// tools/test/mutation/changelog-page-restore.test.js

/**
 * ==============================================================================
 * MODULE: Changelog Page Hand-off and Restore Unit Tests
 * DESCRIPTION:
 * The updater hand-off of a feed list, the restore of the pre-install backup
 * and a document lacking any one element.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { loadPage, release, STRINGS } from './lib/changelog-dom.js';
import {
	BACKUP,
	BACKUP_TIME,
	INSTALL,
	installer,
	button,
	panel,
	showing,
	FAILURE
} from './lib/changelog-install.js';

const HANDOFF = (tag) => ({ action: 'install_through_updater', tag, channel: 'main' });

/** A feed-only page on a system whose updater installs the newest release. */
function handoff(globals = {}, tags = ['v3.0.0', 'v2.5.0'], fromFeed = true) {
	const page = loadPage({
		globals: { __installed_version: '2.0.0', __feed_install_handoff: true, ...globals }
	});
	page.g.injectReleases(
		tags.map((tag) => release(tag)),
		'main',
		false,
		fromFeed
	);
	page.take();
	return page;
}

test('the newest release of a feed list goes through the host updater', () => {
	const page = handoff();
	assert.equal(page.text('install-note'), 'Updater does it');
	page.g.requestInstall();
	assert.deepEqual(page.take(), [HANDOFF('v3.0.0')]);
	assert.deepEqual(panel(page), showing('handed v3.0.0 []'));
	assert.equal(button(page).disabled, true);
	page.g.setInstallProgress({ tag: 'v3.0.0', phase: 'handed_off' });
	assert.equal(button(page).disabled, false, 'the updater owns it now');
	page.g.selectRelease(1);
	assert.equal(page.display('install-note'), 'none');
	page.g.requestInstall();
	assert.deepEqual(page.take(), [INSTALL('v2.5.0')]);
});

test('a failed hand-off is retried as a hand-off, another release directly', () => {
	const page = handoff();
	page.g.requestInstall();
	page.g.setInstallProgress({ tag: 'v3.0.0', phase: 'installing' });
	page.g.setInstallProgress({ tag: 'v3.0.0', phase: 'failed' });
	page.take();
	page.g.retryInstall();
	assert.deepEqual(page.take(), [HANDOFF('v3.0.0')]);
	page.g.setInstallProgress({ tag: 'v2.5.0', phase: 'failed' });
	page.g.retryInstall();
	assert.deepEqual(page.take(), [INSTALL('v2.5.0')]);
});

test('a hand-off first heard of from the host is retried as one', () => {
	const page = handoff();
	page.g.setInstallProgress({ tag: 'v3.0.0', phase: 'handed_off' });
	page.g.setInstallProgress({ tag: 'v3.0.0', phase: 'failed' });
	page.g.retryInstall();
	assert.deepEqual(page.take(), [HANDOFF('v3.0.0')]);
});

test('no hand-off for an API list, a host without updater or no newer release', () => {
	const cases = [
		handoff({}, ['v3.0.0'], false),
		handoff({ __feed_install_handoff: 'yes' }, ['v3.0.0']),
		handoff({ __installed_version: '4.0.0' }, ['v3.0.0'])
	];
	for (const page of cases) {
		assert.equal(page.display('install-note'), 'none');
		page.g.requestInstall();
		assert.equal(page.take()[0].action, 'install_release');
	}
});

test('the updater’s release is the newest this system can run', () => {
	const page = handoff({ __running_system: { name: 'macOS', version: '13' } }, []);
	page.g.injectReleases(
		[release('v3.0.0', { body: 'Minimum system: macOS 14' }), release('v2.5.0')],
		'main',
		false,
		true
	);
	page.g.selectRelease(1);
	assert.equal(page.text('install-note'), 'Updater does it');
	page.take();
	page.g.requestInstall();
	assert.deepEqual(page.take(), [HANDOFF('v2.5.0')]);
});

test('a later API list ends the hand-off', () => {
	const page = handoff();
	page.g.injectReleases([release('v3.0.0')], 'main');
	assert.equal(page.display('install-note'), 'none');
});

/** The restore banner as the user sees it. */
function restore(page) {
	const el = page.$('btn-restore');
	return {
		banner: page.display('restore-banner'),
		failed: page.$('restore-banner').classList.contains('failed'),
		text: page.text('restore-text'),
		button: el.textContent,
		shown: el.style.display,
		disabled: el.disabled
	};
}

const OFFERED = {
	banner: 'flex',
	failed: false,
	text: `saved v1.0.0 ${BACKUP_TIME} []`,
	button: 'Restore',
	shown: '',
	disabled: false
};

test('a restorable backup is offered and restored', () => {
	const page = installer({ __restorable_backup: BACKUP });
	assert.deepEqual(restore(page), OFFERED);
	page.$('btn-restore').click();
	assert.deepEqual(page.take(), [{ action: 'restore_backup', id: 'b1' }]);
	const running = { ...OFFERED, text: 'restoring v1.0.0 []', disabled: true };
	assert.deepEqual(restore(page), running);
	page.g.requestRestore();
	page.g.setRestoreProgress({ phase: 'restoring', backup_path: '/p' });
	assert.deepEqual(restore(page), { ...running, text: 'restoring v1.0.0 [/p]' });
	page.g.requestRestore();
	assert.deepEqual(page.take(), []);
	page.g.setRestoreProgress({ phase: 'restored' });
	assert.deepEqual(restore(page), {
		...OFFERED,
		text: 'restored v1.0.0 []',
		shown: 'none',
		disabled: true
	});
	page.g.requestRestore();
	assert.deepEqual(page.take(), []);
});

test('a failed restore says why and can be asked again, clean', () => {
	const page = installer({ __restorable_backup: BACKUP });
	page.g.setRestoreProgress({ phase: 'failed' });
	const failed = { ...OFFERED, failed: true, text: 'restore failed v1.0.0 []' };
	assert.deepEqual(restore(page), failed);
	const key = 'changelog_window.restore_error_locked';
	page.g.setRestoreProgress({ phase: 'failed', reason_key: key, backup_path: '/p' });
	assert.deepEqual(restore(page), { ...failed, text: 'locked v1.0.0' });
	for (const bad of [`x.${key}`, `${key}9`]) {
		page.g.setRestoreProgress({ phase: 'failed', reason_key: bad });
		assert.equal(page.text('restore-text'), 'restore failed v1.0.0 []');
	}
	page.g.setRestoreProgress({ phase: 'failed', reason_key: key, backup_path: '/p' });
	page.g.requestRestore();
	assert.equal(page.text('restore-text'), 'restoring v1.0.0 []');
	assert.deepEqual(page.take(), [{ action: 'restore_backup', id: 'b1' }]);
});

test('a failed restore stays said without a backup', () => {
	const page = loadPage();
	page.take();
	page.g.requestRestore();
	assert.deepEqual(page.take(), []);
	page.g.setRestoreProgress({ phase: 'failed' });
	assert.deepEqual(restore(page), {
		banner: 'flex',
		failed: true,
		text: 'restore failed  []',
		button: 'Restore',
		shown: 'none',
		disabled: false
	});
	page.g._i18n_strings = { 'changelog_window.restore_error_unexpected': '[{date}{tag}]' };
	page.g.applyLabels();
	assert.equal(page.text('restore-text'), '[]', 'no backup, no date and no tag');
});

test('a malformed restore message is ignored', () => {
	const page = installer({ __restorable_backup: BACKUP });
	for (const message of [
		null,
		'restored',
		Object.assign(() => {}, { phase: 'restored' }),
		{ phase: 'nope' }
	]) {
		page.g.setRestoreProgress(message);
		assert.deepEqual(restore(page), OFFERED);
	}
});

test('no restore while an install runs', () => {
	const page = installer({ __restorable_backup: BACKUP });
	page.g.requestInstall();
	page.g.applyLabels();
	assert.equal(page.$('btn-restore').disabled, true);
	page.take();
	page.g.requestRestore();
	assert.deepEqual(page.take(), []);
});

test('only a backup with an id is offered; its date and tag are optional', () => {
	for (const backup of [null, 'b1', {}, { id: 3 }, Object.assign(() => {}, { id: 'b1' })]) {
		assert.equal(restore(installer({ __restorable_backup: backup })).banner, 'none');
	}
	assert.equal(restore(installer({ __restorable_backup: { id: 'b2' } })).text, 'saved   []');
	const odd = installer({ __restorable_backup: { id: 'b3', created_at: 'yesterday' } });
	assert.equal(odd.text('restore-text'), 'saved  yesterday []');
	odd.g._i18n_strings = {};
	odd.g.applyLabels();
	assert.equal(odd.text('restore-text'), '');
	assert.equal(odd.text('btn-restore'), '');
});

const ELEMENTS = [
	'btn-install',
	'btn-install-retry',
	'btn-install-restart',
	'btn-restore',
	'btn-subscribe',
	'btn-subscribe-confirm',
	'btn-subscribe-cancel',
	'btn-github',
	'btn-retry',
	'btn-releases-page',
	'release-tag',
	'release-meta',
	'release-body',
	'release-list',
	'channel-toggle',
	'subscribe-banner',
	'subscribe-text',
	'subscribe-confirm',
	'subscribe-confirm-text',
	'install-note',
	'install-panel',
	'install-text',
	'install-status',
	'install-bar',
	'install-failure-actions',
	'restore-banner',
	'restore-text',
	'loading-overlay',
	'error-overlay',
	'error-text'
];

test('a page lacking any one element still lists, installs and restores', () => {
	for (const id of ELEMENTS) {
		const page = loadPage({
			omit: [id],
			globals: { __installed_version: '2.0.0', __restorable_backup: BACKUP }
		});
		assert.equal(page.$(id), null, id);
		page.g.injectError('boom');
		page.g.injectReleases([], 'main');
		page.g.injectReleases([release('v3.0.0')], 'main');
		page.g.applyLabels();
		page.g.setSubscribedChannel('dev');
		page.g.clearContent();
		page.g.selectRelease(0);
		page.take();
		page.g.requestInstall();
		page.g.setInstallProgress(FAILURE);
		page.g.requestRestore();
		assert.deepEqual(page.take(), [INSTALL('v3.0.0'), { action: 'restore_backup', id: 'b1' }], id);
		page.g.retry();
		assert.deepEqual(page.take(), [{ action: 'fetch', channel: 'main' }], id);
	}
});

test('a catalogue arriving late fills an install already on screen', () => {
	const page = installer({}, { strings: null });
	page.g.requestInstall();
	assert.equal(page.text('install-text'), '');
	page.g._i18n_strings = STRINGS;
	page.g.applyLabels();
	assert.equal(page.text('install-text'), 'backup v3.0.0 []');
});
