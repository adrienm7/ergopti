// tools/test/mutation/changelog-page-install-failure.test.js

/**
 * ==============================================================================
 * MODULE: Changelog Page Install Failure Unit Tests
 * DESCRIPTION:
 * A managed failure's report and its own actions, and the install context a
 * host sends.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { loadPage, markup, plain } from './lib/changelog-dom.js';
import {
	BACKUP,
	installer,
	button,
	panel,
	showing,
	REPORT,
	FAILURE
} from './lib/changelog-install.js';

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
