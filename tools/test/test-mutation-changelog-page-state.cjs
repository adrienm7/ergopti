// tools/test/test-mutation-changelog-page-state.cjs

/**
 * ==============================================================================
 * MODULE: Versions Window State Unit Tests
 * DESCRIPTION:
 * What the Versions window shows when one list, load or error follows another:
 * the active tab, the install button and the selected row, the question about a
 * restart, and the paths a restore reports.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { loadPage, release, STRINGS } = require('./mutation/lib/changelog-dom.js');

const INSTALLED = { __installed_version: '1.0.0', __feed_install_handoff: true };

/** The channel ids of the tabs that are pressed. */
function pressedTabs(page) {
	return Array.from(page.$('channel-toggle').children)
		.filter((tab) => tab.getAttribute('aria-pressed') === 'true')
		.map((tab) => tab.getAttribute('data-channel'));
}

test('a list delivered for another channel moves the pressed tab to it', () => {
	const page = loadPage();
	page.g.injectReleases([release('v1.0.0')], 'main');
	assert.deepEqual(pressedTabs(page), ['main']);
	page.g.injectReleases([release('v1.1.0-dev.2')], 'dev');
	assert.deepEqual(pressedTabs(page), ['dev']);
});

test('a new host context after an error left on a feed list is still adopted', () => {
	const page = loadPage({ globals: INSTALLED });
	page.g.injectReleases([release('v2.0.0')], 'main', false, true);
	page.g.injectError('broken');
	page.g.setInstallContext({ installed: '1.0.1' });
	assert.equal(page.text('error-text'), 'broken');
	// The list is no longer complete: the row is a plain one, without the updater note.
	assert.equal(page.text('install-note'), '');
	assert.equal(page.display('btn-install'), 'block');
});

test('switching channel while a feed list was on screen starts a clean load', () => {
	const page = loadPage({ globals: INSTALLED });
	page.g.injectReleases([release('v2.0.0')], 'main', false, true);
	page.g.retry();
	assert.deepEqual(page.listed(), []);
	assert.equal(page.display('btn-install'), 'none');
});

test('clicking the tab on screen leaves the restart question, even with one release', () => {
	const page = loadPage({
		globals: { __subscribed_channel: 'main', __channel_switch_restarts: true }
	});
	page.g.injectReleases([release('v1.1.0-dev.1')], 'dev');
	page.g.requestSubscription();
	assert.equal(page.display('subscribe-confirm'), 'flex');
	page.g.setChannel('dev');
	assert.equal(page.display('subscribe-confirm'), 'flex');
});

test('an empty list takes away the install button of the previous one', () => {
	const page = loadPage({ globals: { __installed_version: '1.0.0' } });
	page.g.injectReleases([release('v2.0.0')], 'main');
	assert.equal(page.display('btn-install'), 'block');
	page.g.injectReleases([], 'main');
	assert.equal(page.display('btn-install'), 'none');
});

test('the eleventh release is the one marked when it is picked', () => {
	const page = loadPage();
	const list = Array.from({ length: 12 }, (_, index) => release(`v1.0.${20 - index}`));
	page.g.injectReleases(list, 'main');
	page.g.selectRelease(10);
	const current = page
		.items()
		.map((item, index) => (item.getAttribute('aria-current') === 'true' ? index : null))
		.filter((index) => index !== null);
	assert.deepEqual(current, [10]);
});

test('no backup path is written before a restore has reported one', () => {
	const strings = {
		...STRINGS,
		'changelog_window.restore_available': 'Saved {tag}[{path}]',
		'changelog_window.restore_running': 'Restoring {tag}[{path}]'
	};
	const page = loadPage({
		strings,
		globals: { __restorable_backup: { id: 'b1', tag: 'v0.9.0' } }
	});
	assert.equal(page.text('restore-text'), 'Saved v0.9.0[]');
	page.g.setRestoreProgress({ phase: 'failed', backup_path: '/tmp/kept' });
	page.g.requestRestore();
	assert.equal(page.text('restore-text'), 'Restoring v0.9.0[]');
});
