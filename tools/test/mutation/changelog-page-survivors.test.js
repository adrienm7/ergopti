// tools/test/mutation/changelog-page-survivors.test.js

/**
 * ==============================================================================
 * MODULE: Changelog Page Edge Unit Tests
 * DESCRIPTION:
 * The Versions page with a catalogue missing a channel label, after an error
 * is left behind, and for a feed list delivered by the host.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { loadPage, release } from './lib/changelog-dom.js';
import { FEED } from './lib/changelog-feed.js';

test('a channel without a label leaves its placeholder empty', () => {
	const page = loadPage({
		strings: { 'changelog_window.subscribe': 'Follow {channel}' },
		globals: { __subscribed_channel: 'main' }
	});
	page.g.setSubscribedChannel('main', true);
	page.g.setChannel('dev');
	assert.equal(page.text('btn-subscribe'), 'Follow ');
});

test('a retry takes the error off the screen while it loads', () => {
	const page = loadPage();
	page.g.injectError('broken');
	assert.equal(page.display('error-overlay'), 'flex');
	page.g.retry();
	assert.equal(page.display('error-overlay'), 'none');
});

test('a list that arrives after an error takes the error off the screen', () => {
	const page = loadPage();
	page.g.injectError('broken');
	page.g.injectReleases([], 'main');
	assert.equal(page.display('error-overlay'), 'none');
});

test('a feed the host delivers is offered to the host updater', () => {
	const page = loadPage({
		globals: { __installed_version: '1.0.0', __feed_install_handoff: true }
	});
	page.g.injectReleasesFeed(FEED, 'main');
	page.take();
	page.g.requestInstall();
	assert.deepEqual(
		page.take().map((message) => message.action),
		['install_through_updater']
	);
});

test('only the whole of an error key of this page is looked up', () => {
	const strings = {
		'changelog_window.error_network': 'E-network',
		'other.changelog_window.error_parse': 'leaked',
		'changelog_window.error_parse.other': 'leaked'
	};
	for (const key of Object.keys(strings).slice(1)) {
		const page = loadPage({ host: 'document', strings });
		page.respond({ action: 'releases_error', error_key: key });
		assert.equal(page.text('error-text'), 'E-network', key);
	}
});

test('an empty answer of the host changes nothing', () => {
	const page = loadPage({ host: 'document' });
	page.respond(null);
	assert.equal(page.display('error-overlay'), 'none');
});

test('an interim list is never handed to the host updater, whatever it was read from', () => {
	const page = loadPage({
		globals: { __installed_version: '1.0.0', __feed_install_handoff: true }
	});
	page.g.injectReleases([release('v2.0.0')], 'main', true, true);
	page.take();
	page.g.requestInstall();
	assert.deepEqual(
		page.take().map((message) => message.action),
		['install_release']
	);
});
