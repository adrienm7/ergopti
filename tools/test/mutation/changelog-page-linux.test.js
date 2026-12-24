// tools/test/mutation/changelog-page-linux.test.js

/**
 * ==============================================================================
 * MODULE: Changelog Page Linux Host Unit Tests
 * DESCRIPTION:
 * What the Versions page does with each of the Linux host's answers.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { loadPage, release } from './lib/changelog-dom.js';
import { error, FEED } from './lib/changelog-feed.js';

/** A Linux page whose document handshake is complete. */
function linux() {
	const page = loadPage({ host: 'document' });
	const nonce = '01'.repeat(18);
	page.g.initializeLinuxDocumentBridge('changelog_bridge', 1, 'A'.repeat(24), nonce);
	page.g.confirmLinuxDocumentBridge('changelog_bridge', 1, 'A'.repeat(24), nonce);
	page.take();
	return page;
}

test('only a capable host gets a response handler', () => {
	assert.equal(loadPage().g.__hostBridgeResponse, undefined);
	assert.equal(typeof linux().g.__hostBridgeResponse, 'function');
});

test('Linux answers for another bridge, or unreadable ones, are ignored', () => {
	const page = linux();
	page.respond({ action: 'releases_error' }, 'dl_bridge');
	page.g.__hostBridgeResponse('changelog_bridge', false, 'not json');
	page.g.__hostBridgeResponse('changelog_bridge', false, 'null');
	assert.equal(error(page), null);
});

test('a refused URL opening shows why; an accepted one changes nothing', () => {
	const page = linux();
	page.respond({ action: 'open_url', opened: true, subscribed_channel: 'dev' });
	assert.equal(error(page), null);
	assert.equal(page.display('subscribe-banner'), 'none', 'no context is read from it');
	page.respond({ action: 'open_url', opened: false, error: 'blocked' });
	assert.equal(error(page), 'blocked');
	page.respond({ action: 'open_url' });
	assert.equal(error(page), 'E-network');
});

test('a Linux release error names only a changelog error key', () => {
	const page = linux();
	const cases = [
		['changelog_window.error_rate_limited', 'E-rate'],
		['changelog_window.error_parse', 'E-parse'],
		['x.changelog_window.error_parse', 'E-network'],
		['changelog_window.error_parse9', 'E-network'],
		['button.confirm', 'E-network'],
		[undefined, 'E-network']
	];
	for (const [key, text] of cases) {
		page.respond({ action: 'releases_error', error_key: key, subscribed_channel: 'dev' });
		assert.equal(error(page), text, String(key));
	}
	assert.equal(page.display('subscribe-banner'), 'none', 'no context is read from it');
});

test('a Linux channel change is accepted unless the host says ok false', () => {
	const page = linux();
	page.respond({ action: 'channel_changed', channel: 'dev' });
	assert.equal(page.text('subscribe-text'), 'You follow Beta');
	page.respond({ action: 'channel_changed', channel: 'dev', ok: false });
	assert.equal(page.text('subscribe-text'), 'Refused');
	page.respond({
		action: 'channel_changed',
		channel: 'main',
		ok: true,
		subscribed_channel: 'dev'
	});
	assert.equal(page.display('subscribe-banner'), 'none', 'the answer’s channel wins');
});

test('Linux install and restore progress reach their panels', () => {
	const page = linux();
	page.respond({
		action: 'install_progress',
		tag: 'v2',
		phase: 'installing',
		subscribed_channel: 'dev'
	});
	assert.equal(page.text('install-text'), 'installing v2 []');
	page.respond({ action: 'restore_progress', phase: 'failed', subscribed_channel: 'dev' });
	assert.equal(page.text('restore-text'), 'restore failed  []');
	assert.equal(page.display('subscribe-banner'), 'none', 'no context is read from either');
});

test('a Linux release answer carries the install context and the subscription', () => {
	const page = linux();
	page.respond({
		action: 'releases',
		channel: 'main',
		releases: [release('v2.0.0')],
		subscribed_channel: 'dev',
		install: { installed: 'v2.0.0' }
	});
	assert.equal(page.text('subscribe-text'), 'You follow Beta');
	assert.equal(page.text('install-note'), 'You run it');
	assert.deepEqual(page.listed(), ['v2.0.0']);
});

test('other Linux answers only set the context', () => {
	const page = linux();
	page.respond({ action: 'context', releases: [release('v2.0.0')], subscribed_channel: 'dev' });
	assert.deepEqual(page.listed(), []);
	assert.equal(page.text('subscribe-text'), 'You follow Beta');
	page.respond({ action: 'context', subscribed_channel: 3 });
	assert.equal(page.text('subscribe-text'), 'You follow Beta');
});

test('the Linux cache miss shows the tab being loaded and keeps waiting', () => {
	const page = linux();
	const tabs = () => page.$('channel-toggle').children;
	const first = tabs()[0];
	page.respond({ action: 'releases', cache_miss: true, channel: 'main' });
	assert.equal(tabs()[0], first, 'the same channel redraws nothing');
	page.respond({ action: 'releases', cache_miss: true, channel: 'nope' });
	assert.equal(tabs()[0], first);
	page.respond({ action: 'releases', cache_miss: true, channel: 'dev' });
	assert.equal(tabs()[1].getAttribute('aria-pressed'), 'true');
	assert.equal(error(page), null);
	assert.equal(page.display('loading-overlay'), 'flex');
});

test('the Linux cache miss redraws the banner for the new tab', () => {
	const page = linux();
	page.respond({ action: 'context', subscribed_channel: 'main' });
	page.respond({ action: 'releases', cache_miss: true, channel: 'dev' });
	assert.equal(page.display('subscribe-banner'), 'flex');
});

test('a Linux feed or response text goes through its own reader', () => {
	const feed = linux();
	feed.respond({ action: 'releases', channel: 'dev', feed: FEED });
	assert.deepEqual(feed.listed(), ['v2.0.1-dev.1', 'v2.0.0']);
	const json = linux();
	json.respond({ action: 'releases', channel: 'main', json: JSON.stringify([release('v2.0.0')]) });
	assert.deepEqual(json.listed(), ['v2.0.0']);
});

test('the Linux cached release is shown without being kept for the tabs', () => {
	const page = linux();
	page.respond({ action: 'releases', channel: 'main', releases: [release('v2.0.0')] });
	assert.deepEqual(page.listed(), ['v2.0.0']);
	page.g.setChannel('dev');
	assert.deepEqual(page.listed(), [], 'the tab is fetched again');
	assert.equal(page.display('loading-overlay'), 'flex');
});
