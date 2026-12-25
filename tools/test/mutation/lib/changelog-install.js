// tools/test/mutation/lib/changelog-install.js

/**
 * ==============================================================================
 * MODULE: Changelog Page Install Fixtures
 * DESCRIPTION:
 * The page on an installed build and what its install controls show, shared by
 * the install, progress, failure and restore tests.
 * ==============================================================================
 */

import { loadPage, release } from './changelog-dom.js';

const BACKUP = { id: 'b1', created_at: '2026-03-05T12:30:00Z', tag: 'v1.0.0' };

const BACKUP_TIME = new Date(BACKUP.created_at).toLocaleString(undefined, {
	year: 'numeric',
	month: 'short',
	day: 'numeric',
	hour: '2-digit',
	minute: '2-digit'
});

const INSTALL = (tag, channel = 'main') => ({ action: 'install_release', tag, channel });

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

export { BACKUP, BACKUP_TIME, INSTALL, installer, button, panel, showing, READY, REPORT, FAILURE };
