// tools/test/mutation/changelog-page-install-progress.test.js

/**
 * ==============================================================================
 * MODULE: Changelog Page Install Progress Unit Tests
 * DESCRIPTION:
 * The measured download, the retry, the refused restart and the pending install
 * a host seeds.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { loadPage, release } from './lib/changelog-dom.js';
import { INSTALL, installer, button, panel, showing } from './lib/changelog-install.js';

/** A downloading frame of v3.0.0. */
function frame(done, total, tag = 'v3.0.0') {
	return { tag, phase: 'downloading', bytes_done: done, bytes_total: total };
}

const MB = (n) =>
	new Intl.NumberFormat('en', { style: 'unit', unit: 'megabyte', maximumFractionDigits: 0 }).format(
		n
	);

test('a measured download shows size and speed, and a bar below 100', () => {
	const page = installer();
	let now = 1000;
	page.g.Date = { now: () => now };
	page.g.setInstallProgress(frame(20e6, 80e6));
	const first = `download v3.0.0 [] — ${MB(20)} / ${MB(80)}`;
	assert.deepEqual(panel(page), showing(first, { bar: 25 }));
	now = 3000;
	page.g.setInstallProgress(frame(60e6, 80e6));
	assert.match(page.text('install-text'), /^download v3\.0\.0 \[\] — 60 MB \/ 80 MB — 20 MB\/s$/);
	page.g.setInstallProgress(frame(80e6, 80e6));
	assert.equal(page.$('install-bar').value, 99);
});

test('an unknown total measures without a bar', () => {
	const page = installer();
	page.g.setInstallProgress(frame(20e6, '80000000'));
	assert.equal(page.text('install-text'), `download v3.0.0 [] — ${MB(20)}`);
	assert.equal(page.$('install-bar').hidden, true);
	assert.equal(page.$('install-bar').value, 0);
});

test('a frame without bytes keeps the last measure of that release only', () => {
	const page = installer();
	page.g.setInstallProgress(frame(0, 80e6));
	assert.equal(page.$('install-bar').value, 0);
	assert.equal(page.$('install-bar').hidden, false);
	for (const done of [undefined, '5', NaN, Infinity, -1]) {
		page.g.setInstallProgress(frame(40e6, 80e6));
		page.g.setInstallProgress(frame(done, 80e6));
		assert.equal(page.$('install-bar').value, 50, String(done));
	}
	page.g.setInstallProgress(frame(undefined, 80e6, 'v4'));
	assert.equal(page.text('install-text'), 'download v4 []');
	assert.equal(page.$('install-bar').hidden, true);
});

test('the measure never goes back within a download, and starts over after it', () => {
	const page = installer();
	page.g.setInstallProgress(frame(60e6, 80e6));
	page.g.setInstallProgress(frame(20e6, 80e6));
	assert.equal(page.$('install-bar').value, 75);
	page.g.setInstallProgress(frame(undefined, 80e6));
	page.g.setInstallProgress(frame(20e6, 80e6));
	assert.equal(page.$('install-bar').value, 75, 'a frame without bytes keeps the meter');
	page.g.setInstallProgress(frame(20e6, 80e6, 'v4'));
	assert.equal(page.$('install-bar').value, 25, 'another release has its own');
	page.g.setInstallProgress({ tag: 'v4', phase: 'installing', bytes_done: 1 });
	assert.equal(page.$('install-bar').hidden, true);
	page.g.setInstallProgress(frame(10e6, 80e6, 'v4'));
	assert.equal(page.$('install-bar').value, 12);
});

test('a later phase drops the measure of the finished download', () => {
	const page = installer();
	page.g.setInstallProgress(frame(60e6, 80e6));
	page.g.setInstallProgress({ tag: 'v3.0.0', phase: 'installing' });
	page.g.setInstallProgress({ tag: 'v3.0.0', phase: 'downloading' });
	assert.equal(page.text('install-text'), 'download v3.0.0 []');
	assert.equal(page.$('install-bar').hidden, true);
});

test('a context without a system object keeps the one already known', () => {
	const page = loadPage({
		globals: { __installed_version: '1.0.0', __running_system: { name: 'macOS', version: '13' } }
	});
	page.g.injectReleases([release('v3.0.0', { body: 'Minimum system: macOS 14' })], 'main');
	for (const context of [{}, { system: 'macOS' }]) {
		page.g.setInstallContext(context);
		assert.equal(page.$('btn-install').disabled, true, JSON.stringify(context));
	}
});

test('a retry asks for the same release on the channel it was asked on', () => {
	const page = installer();
	page.g.requestInstall();
	page.g.setChannel('dev');
	page.g.setInstallProgress({ tag: 'v3.0.0', phase: 'failed' });
	page.take();
	page.$('btn-install-retry').click();
	assert.deepEqual(page.take(), [INSTALL('v3.0.0')]);
	page.g.retryInstall();
	assert.deepEqual(page.take(), [], 'only a failed install is retried');
});

test('an install the page did not ask for is on the channel shown', () => {
	const page = installer();
	page.g.requestInstall();
	page.g.setChannel('dev');
	page.g.setInstallProgress({ tag: 'v9', phase: 'failed' });
	page.take();
	page.g.retryInstall();
	assert.deepEqual(page.take(), [INSTALL('v9', 'dev')]);
});

test('no retry without a failure, nor on a build that cannot install', () => {
	const page = installer();
	page.g.retryInstall();
	assert.deepEqual(page.take(), []);
	page.g.setInstallProgress({ tag: 'v3.0.0', phase: 'failed' });
	page.g.setInstallContext({ blocked_key: 'changelog_window.install_blocked_source_run' });
	page.g.retryInstall();
	assert.deepEqual(page.take(), []);
});

test('a restart the host refused is offered once, until the next phase', () => {
	const page = installer();
	page.g.completeInstallRestart();
	page.g.setInstallProgress({ tag: 'v3.0.0', phase: 'installing' });
	page.g.completeInstallRestart();
	assert.deepEqual(page.take(), []);
	page.g.setInstallProgress({ tag: 'v3.0.0', phase: 'restart_pending' });
	assert.deepEqual(panel(page), showing('pending v3.0.0 []', { restart: '' }));
	assert.equal(button(page).disabled, true);
	page.$('btn-install-restart').click();
	assert.equal(page.$('btn-install-restart').disabled, true);
	page.g.completeInstallRestart();
	assert.deepEqual(page.take(), [{ action: 'complete_install_restart', tag: 'v3.0.0' }]);
});

test('a pending install seeded by the host is shown from the start', () => {
	const page = loadPage({ globals: { __install_pending: { tag: 'v3', backup_path: '/b' } } });
	assert.deepEqual(panel(page), showing('pending v3 [/b]', { restart: '' }));
	const bare = loadPage({ globals: { __install_pending: { tag: 'v3' } } });
	assert.equal(bare.text('install-text'), 'pending v3 []');
	for (const pending of [null, 'v3', {}, { tag: 3 }, Object.assign(() => {}, { tag: 'v3' })]) {
		const none = loadPage({ globals: { __install_pending: pending } });
		assert.equal(none.display('install-panel'), 'none');
	}
});

test('a pending install takes over only a finished one', () => {
	const pending = { pending: { tag: 'v9' } };
	const page = installer();
	page.g.requestInstall();
	page.g.setInstallContext(pending);
	assert.equal(page.text('install-text'), 'backup v3.0.0 []');
	for (const phase of ['failed', 'handed_off']) {
		page.g.setInstallProgress({ tag: 'v3.0.0', phase });
		page.g.setInstallContext(pending);
		assert.equal(page.text('install-text'), 'pending v9 []', phase);
	}
});

test('a failure after an adopted restart retries a direct install on its channel', () => {
	const page = loadPage({
		globals: { __installed_version: '1.0.0', __install_pending: { tag: 'v3' } }
	});
	page.take();
	page.g.setInstallProgress({ tag: 'v3', phase: 'failed' });
	page.g.retryInstall();
	assert.deepEqual(page.take(), [INSTALL('v3')]);
});

test('only a named release is ever posted', () => {
	const page = installer();
	for (const tag of ['', 3, undefined]) {
		page.g._postInstall(tag, 'main');
		page.g._postHandoff(tag, 'main');
	}
	assert.deepEqual(page.take(), []);
	assert.equal(page.display('install-panel'), 'none');
	assert.equal(page.g._fillInstall('changelog_window.install_installing'), 'installing  []');
});
