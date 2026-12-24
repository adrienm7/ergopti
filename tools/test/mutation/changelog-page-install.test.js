// tools/test/mutation/changelog-page-install.test.js

/**
 * ==============================================================================
 * MODULE: Changelog Page Install Unit Tests
 * DESCRIPTION:
 * The Versions page's one-click install and restore: what each row offers, the
 * messages posted, every phase the host reports, the failure's own actions,
 * the updater hand-off of a feed list, and a document lacking any one element.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { loadPage, release, markup, plain, STRINGS } from './lib/changelog-dom.js';

const BACKUP = { id: 'b1', created_at: '2026-03-05T12:30:00Z', tag: 'v1.0.0' };
const BACKUP_TIME = new Date(BACKUP.created_at).toLocaleString(undefined, {
	year: 'numeric',
	month: 'short',
	day: 'numeric',
	hour: '2-digit',
	minute: '2-digit'
});
const INSTALL = (tag, channel = 'main') => ({ action: 'install_release', tag, channel });
const HANDOFF = (tag) => ({ action: 'install_through_updater', tag, channel: 'main' });

/**
 * A page on the main channel, running 2.0.0, listing three releases.
 * @param {Object} [globals] Host seeds added to the installed version.
 * @param {Object} [options] Other loadPage options.
 */
function installer(globals = {}, options = {}) {
	const page = loadPage({ globals: { __installed_version: '2.0.0', ...globals }, ...options });
	page.g.injectReleases([release('v3.0.0'), release('v2.0.0'), release('v1.0.0')], 'main');
	page.take();
	return page;
}

/** The install button as the user sees it. */
function button(page) {
	const el = page.$('btn-install');
	return { shown: el.style.display, text: el.textContent, disabled: el.disabled, title: el.title };
}

/** The install panel as the user sees it. */
function panel(page) {
	return {
		panel: page.display('install-panel'),
		failed: page.$('install-panel').classList.contains('failed'),
		text: page.text('install-text'),
		status: page.text('install-status'),
		bar: page.$('install-bar').hidden ? null : page.$('install-bar').value,
		retry: page.display('btn-install-retry'),
		restart: page.display('btn-install-restart'),
		restartDisabled: page.$('btn-install-restart').disabled
	};
}

/** A panel showing one line of status. */
function showing(text, extra = {}) {
	return {
		panel: 'flex',
		failed: false,
		text,
		status: text,
		bar: null,
		retry: 'none',
		restart: 'none',
		restartDisabled: false,
		...extra
	};
}

const READY = { shown: 'block', text: 'Install', disabled: false, title: '' };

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

test('nothing selected installs nothing', () => {
	const page = loadPage({ globals: { __installed_version: '2.0.0' } });
	page.take();
	page.g.requestInstall();
	assert.deepEqual(page.take(), []);
	assert.equal(button(page).shown, 'none');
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

const REPORT = {
	cause: 'offline',
	message_key: 'network.failure.offline',
	actions: [
		{ id: 'retry', label_key: 'network.action.retry' },
		{ id: 'log', label_key: 'error_dialog.open_log' }
	]
};
const FAILURE = {
	tag: 'v3.0.0',
	phase: 'failed',
	operation: 4,
	failure_epoch: 2,
	failure_report: REPORT
};

test('a managed failure shows its report and its own actions, no plain retry', () => {
	const page = installer();
	page.g.setInstallProgress(FAILURE);
	assert.deepEqual(panel(page), showing('You are offline', { failed: true }));
	const box = page.$('install-failure-actions');
	assert.equal(box.style.display, 'flex');
	assert.equal(
		box.childNodes.map(markup).join(''),
		'<button>Try again</button><button>Open log</button>'
	);
	assert.equal(box.children[0].type, 'button');
	box.children[1].click();
	assert.deepEqual(page.take(), [
		{ action: 'install_failure_action', id: 'log', operation: 4, epoch: 2 }
	]);
	page.g.retryInstall();
	assert.deepEqual(page.take(), []);
	page.g.setInstallProgress({ tag: 'v3.0.0', phase: 'installing' });
	assert.equal(box.style.display, 'none');
	assert.deepEqual(box.children, []);
});

test('a stale or blocked action button posts nothing', () => {
	const page = installer();
	page.g.setInstallProgress(FAILURE);
	const stale = page.$('install-failure-actions').children[0];
	page.g.setInstallProgress(FAILURE);
	stale.click();
	assert.deepEqual(page.take(), []);
	const current = page.$('install-failure-actions').children[0];
	page.g.setInstallContext({ blocked_key: 'changelog_window.install_blocked_source_run' });
	current.click();
	assert.deepEqual(page.take(), []);
});

test('an action without a translation is an empty button', () => {
	const page = installer();
	page.g._i18n_strings = {};
	page.g.setInstallProgress(FAILURE);
	assert.equal(page.$('install-failure-actions').textContent, '');
});

test('a host may flag a failure managed without a report', () => {
	for (const flag of [{ managed_failure: true }, { failure_report: 'x' }]) {
		const page = installer();
		page.g.setInstallProgress({ tag: 'v3.0.0', phase: 'failed', ...flag });
		assert.equal(page.display('btn-install-retry'), 'none', JSON.stringify(flag));
		assert.equal(page.display('install-failure-actions'), 'none');
	}
	const page = installer();
	page.g.setInstallProgress({ tag: 'v3.0.0', phase: 'failed', managed_failure: 'yes' });
	assert.equal(page.display('btn-install-retry'), '');
	page.g.setInstallProgress({ ...FAILURE, phase: 'installing', managed_failure: true });
	assert.equal(page.display('install-failure-actions'), 'none');
	assert.equal(page.text('install-text'), 'installing v3.0.0 []');
});

test('only a complete public report is accepted', () => {
	const page = loadPage();
	const read = (message) => plain(page.g._installFailureReport(message));
	assert.deepEqual(read(FAILURE), REPORT);
	assert.deepEqual(read({ ...FAILURE, operation: 1, failure_epoch: 1 }), REPORT);
	const report = (change) => ({ failure_report: { ...REPORT, ...change } });
	const bad = [
		{ failure_report: undefined },
		{ failure_report: Object.assign(() => {}, REPORT) },
		report({ actions: 'retry' }),
		{ operation: '4' },
		{ operation: 1.5 },
		{ operation: 0 },
		{ failure_epoch: '2' },
		{ failure_epoch: 2.5 },
		{ failure_epoch: 0 },
		report({ cause: ['offline'] }),
		report({ cause: '9offline' }),
		report({ cause: 'offline9' }),
		report({ cause: '' }),
		report({ message_key: ['network.failure.offline'] }),
		report({ message_key: 'x.network.failure.offline' }),
		report({ message_key: 'network.failure.offline9' })
	];
	for (const change of bad) {
		assert.equal(read({ ...FAILURE, ...change }), null, JSON.stringify(change));
	}
});

test('only well-formed, distinct actions are kept', () => {
	const page = loadPage();
	const good = [
		{ id: 'retry', label_key: 'network.action.retry' },
		{ id: 'use_ollama', label_key: 'mlx.use_ollama' },
		{ id: 'log', label_key: 'error_dialog.open_log' }
	];
	const actions = [
		null,
		{ id: ['retry'], label_key: 'network.action.retry' },
		{ id: '9a', label_key: 'network.action.retry' },
		{ id: 'a9', label_key: 'network.action.retry' },
		{ id: 'a', label_key: ['network.action.retry'] },
		{ id: 'b', label_key: 'x.network.action.retry' },
		{ id: 'c', label_key: 'network.action.retry9' },
		{ id: 'd', label_key: 'xerror_dialog.open_log' },
		{ id: 'e', label_key: 'mlx.use_ollamax' },
		good[0],
		{ id: 'retry', label_key: 'mlx.use_ollama' },
		{ ...good[1], extra: 'native' },
		good[2]
	];
	const result = page.g._installFailureReport({
		...FAILURE,
		failure_report: { ...REPORT, actions }
	});
	assert.deepEqual(plain(result.actions), good);
});

test('operation and epoch outside the positive integers are not sent', () => {
	const page = installer();
	page.g.setInstallProgress({ ...FAILURE, operation: 1, failure_epoch: 1 });
	page.$('install-failure-actions').children[0].click();
	assert.deepEqual(page.take(), [
		{ action: 'install_failure_action', id: 'retry', operation: 1, epoch: 1 }
	]);
});

test('the context sets what this build can install and restore', () => {
	const page = installer();
	page.g.setInstallContext({ installed: 'v3.0.0', backup: BACKUP });
	assert.equal(button(page).shown, 'none');
	assert.deepEqual(
		page.items().map((item) => item.classList.contains('installed')),
		[true, false, false]
	);
	assert.equal(page.items()[0].getAttribute('aria-current'), 'true', 'the selection stays');
	assert.equal(page.display('restore-banner'), 'flex');
	page.g.setInstallContext({ installed: '' });
	assert.equal(button(page).shown, 'none', 'the version stays');
	assert.equal(page.display('restore-banner'), 'flex', 'the backup stays');
	page.g.setInstallContext({ backup: null });
	assert.equal(page.display('restore-banner'), 'none');
});

test('a context that is no object changes nothing', () => {
	const page = installer({ __install_blocked_key: 'changelog_window.install_blocked_source_run' });
	for (const context of [null, 'x', Object.assign(() => {}, { installed: 'v3.0.0' })]) {
		page.g.setInstallContext(context);
		assert.equal(button(page).disabled, true);
		assert.equal(button(page).shown, 'block');
	}
});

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
