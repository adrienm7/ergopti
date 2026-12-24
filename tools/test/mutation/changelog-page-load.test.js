// tools/test/mutation/changelog-page-load.test.js

/**
 * ==============================================================================
 * MODULE: Changelog Page Loading Unit Tests
 * DESCRIPTION:
 * The Versions page from its first line to a list or an error: host detection,
 * the channel it opens on, the bridge messages, the Linux host's answers, the
 * injected lists and feeds, the watchdog and the browser preview's own fetch.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { loadPage, release, plain, STRINGS } from './lib/changelog-dom.js';

const API = 'https://api.github.com/repos/adrienm7/ergopti/releases?per_page=20';
const INDEX = 'https://github.com/adrienm7/ergopti/releases';

/** The text of the error overlay, or null while it is hidden. */
function error(page) {
	return page.display('error-overlay') === 'flex' ? page.text('error-text') : null;
}

/**
 * A feed entry of one release.
 * @param {string} tag Release tag.
 * @returns {string}
 */
function entry(tag) {
	return (
		`<entry><link rel="alternate" href="${INDEX}/tag/${tag}"/>` +
		'<updated>2026-03-05T12:30:00Z</updated><content type="html">&lt;p&gt;hi&lt;/p&gt;</content></entry>'
	);
}

const FEED = `<feed>${['v2.0.1-dev.1', 'v2.0.0', 'nightly'].map(entry).join('')}</feed>`;

test('a native host is asked nothing but ready, and the page waits under its watchdog', () => {
	const page = loadPage();
	assert.deepEqual(page.take(), ['ready']);
	assert.equal(page.display('loading-overlay'), 'flex');
	assert.equal(page.display('error-overlay'), 'none');
	assert.deepEqual(page.delays(), [45000]);
	page.advance(44999);
	assert.equal(error(page), null);
	page.advance(1);
	assert.equal(error(page), 'E-timeout');
	assert.equal(page.display('loading-overlay'), 'none');
	assert.equal(page.fetches.length, 0, 'the host owns the network');
});

test('the timeout falls back to the network text, then to nothing', () => {
	for (const [strings, text] of [
		[{ 'changelog_window.error_network': 'E-network' }, 'E-network'],
		[{}, '']
	]) {
		const page = loadPage({ strings });
		page.advance(45000);
		assert.equal(error(page), text);
	}
});

test('a new load disarms the previous watchdog', () => {
	const page = loadPage();
	page.advance(1000);
	page.g.retry();
	assert.deepEqual(page.delays(), [45000]);
	page.advance(44999);
	assert.equal(error(page), null);
	page.advance(1);
	assert.equal(error(page), 'E-timeout');
});

test('data ends the load: no watchdog is left to fire', () => {
	const page = loadPage();
	page.g.injectReleases([release('v1.0.0')], 'main');
	assert.deepEqual(page.delays(), []);
	assert.equal(page.display('loading-overlay'), 'none');
});

test('a host is a WebView2 bridge, a WKWebView handler or a declared capability', () => {
	const native = [
		{ host: 'webkit' },
		{ host: 'webview' },
		{ host: 'none', globals: { __ergopti_host_capabilities: { document_bridge: true } } }
	];
	for (const options of native) {
		const page = loadPage(options);
		page.advance(0);
		assert.equal(page.fetches.length, 0, options.host);
		assert.deepEqual(page.delays(), [45000]);
	}
	const previews = [
		{},
		{ chrome: {} },
		{ chrome: { webview: {} } },
		{ chrome: { webview: { postMessage: 'no' } } },
		{ webkit: {} },
		{ webkit: { messageHandlers: {} } }
	];
	for (const globals of previews) {
		const page = loadPage({ host: 'none', globals });
		assert.equal(page.fetches.length, 0, 'the fetch is deferred');
		page.advance(0);
		assert.equal(page.fetches.length, 1, JSON.stringify(globals));
	}
});

test('the window opens on the asked channel, else the subscribed one, else the first', () => {
	const cases = [
		[{}, 'main'],
		[{ __subscribed_channel: 'dev' }, 'dev'],
		[{ __subscribed_channel: 'dev', __changelog_channel: 'stable' }, 'main'],
		[{ __changelog_channel: 'nope', __subscribed_channel: 'dev' }, 'dev']
	];
	for (const [globals, channel] of cases) {
		const page = loadPage({ globals });
		const active = page.$('channel-toggle').children.filter((b) => b.classList.contains('active'));
		assert.deepEqual(
			active.map((b) => b.getAttribute('data-channel')),
			[channel]
		);
	}
});

test('the page waits for DOMContentLoaded while the document is loading', () => {
	const page = loadPage({ readyState: 'loading' });
	assert.deepEqual(page.take(), []);
	page.$('btn-releases-page').click();
	assert.deepEqual(page.take(), [], 'no listener before the event');
	for (const listener of page.doc.listeners.DOMContentLoaded) listener();
	assert.deepEqual(page.take(), ['ready']);
	page.$('btn-releases-page').click();
	assert.deepEqual(page.take(), [{ action: 'open_url', url: INDEX }]);
});

test('a session token is carried by every message, and only a string is one', () => {
	const page = loadPage({ globals: { __changelog_session: 's-1' } });
	assert.deepEqual(page.take(), [{ action: 'ready', session: 's-1' }]);
	page.g.openReleasesPage();
	assert.deepEqual(page.take(), [{ action: 'open_url', url: INDEX, session: 's-1' }]);
	assert.deepEqual(loadPage({ globals: { __changelog_session: 7 } }).take(), ['ready']);
	const webview = loadPage({ host: 'webview' });
	webview.take();
	webview.g.openReleasesPage();
	assert.deepEqual(webview.take(), [{ action: 'open_url', url: INDEX }]);
});

test('the repository is the host’s when it names one', () => {
	const page = loadPage({
		host: 'none',
		globals: { __changelog_gh_owner: 'me', __changelog_gh_repo: 'fork' }
	});
	page.advance(0);
	assert.equal(page.fetches[0].url, 'https://api.github.com/repos/me/fork/releases?per_page=20');
});

test('the Retry and releases-page buttons of the error overlay work', () => {
	const page = loadPage();
	page.take();
	page.g.injectError('boom');
	page.$('btn-releases-page').click();
	page.$('btn-retry').click();
	assert.deepEqual(page.take(), [
		{ action: 'open_url', url: INDEX },
		{ action: 'fetch', channel: 'main' }
	]);
	assert.equal(error(page), null);
	assert.equal(page.display('loading-overlay'), 'flex');
});

test('an error shows its message, a default one, or the built-in French one', () => {
	const page = loadPage();
	page.g.injectError('boom');
	assert.equal(error(page), 'boom');
	assert.equal(page.display('loading-overlay'), 'none');
	assert.deepEqual(page.delays(), [], 'the watchdog is disarmed');
	page.g.injectError('');
	assert.equal(error(page), 'E-network');
	const bare = loadPage({ strings: null });
	bare.g.injectError();
	assert.equal(error(bare), 'Impossible de charger les versions.');
});

test('a complete list is kept for the other tabs; a new list replaces an error', () => {
	const page = loadPage();
	page.g.injectError('boom');
	page.g.injectReleases([null, 'text', release('v2.0.1-dev.1'), 7, release('v2.0.0')], 'main');
	assert.equal(error(page), null);
	assert.deepEqual(page.listed(), ['v2.0.0'], 'the stable view hides prereleases');
	assert.equal(page.text('release-tag'), 'v2.0.0');
	page.take();
	page.g.setChannel('dev');
	assert.deepEqual(page.listed(), ['v2.0.1-dev.1', 'v2.0.0']);
	assert.equal(page.text('release-tag'), 'v2.0.1-dev.1');
	assert.deepEqual(page.take(), [], 'no message and no download');
});

test('an interim list is shown but not kept for the other tabs', () => {
	const page = loadPage();
	page.take();
	page.g.injectReleases([release('v2.0.0')], 'main', true);
	assert.deepEqual(page.listed(), ['v2.0.0']);
	page.g.setChannel('dev');
	assert.deepEqual(page.take(), [{ action: 'fetch', channel: 'dev' }]);
});

test('a list without a channel is for the one on screen; an unknown channel is refused', () => {
	const page = loadPage({ globals: { __changelog_channel: 'dev' } });
	page.g.injectReleases([release('v2.0.1-dev.1')]);
	assert.deepEqual(page.listed(), ['v2.0.1-dev.1']);
	for (const args of [[[], 'nope'], [{}, 'dev'], [null]]) {
		page.g.injectReleases([release('v2.0.1-dev.1')], 'dev');
		page.g.injectReleases(...args);
		assert.equal(error(page), 'E-parse', JSON.stringify(args));
	}
});

test('an empty list after a full one clears the previous release', () => {
	const page = loadPage();
	page.g.injectReleases([release('v2.0.0')], 'main');
	page.g.injectReleases([], 'main');
	assert.equal(page.$('release-tag').hidden, true);
	assert.equal(page.text('release-body'), '');
	assert.equal(page.display('btn-github'), 'none');
	assert.deepEqual(
		page.$('release-list').children.map((li) => li.textContent),
		['No release']
	);
});

test('response text is parsed as data and must be an array', () => {
	const page = loadPage();
	page.g.injectReleasesJson(JSON.stringify([release('v2.0.0')]), 'main');
	assert.deepEqual(page.listed(), ['v2.0.0']);
	for (const text of ['{}', 'alert(1)', '"a"']) {
		page.g.injectReleasesJson(text, 'main');
		assert.equal(error(page), 'E-parse', text);
	}
});

test('a feed lists its releases, marked as the registry says their channel is', () => {
	const page = loadPage();
	page.g.injectReleasesFeed(FEED, 'dev');
	assert.deepEqual(page.listed(), ['v2.0.1-dev.1', 'v2.0.0']);
	assert.deepEqual(
		page.items().map((item) => item.classList.contains('prerelease')),
		[true, false]
	);
	page.take();
	page.g.setChannel('main');
	assert.deepEqual(page.listed(), ['v2.0.0'], 'the feed list is complete');
	assert.deepEqual(page.take(), []);
});

test('a document that is no feed shows the parse error', () => {
	const page = loadPage();
	page.g.injectReleasesFeed('<html></html>', 'main');
	assert.equal(error(page), 'E-parse');
});

test('switching tabs during a load asks the host again, even for the same tab', () => {
	const page = loadPage();
	page.take();
	page.g.setChannel('main');
	assert.deepEqual(page.take(), [{ action: 'fetch', channel: 'main' }]);
	page.g.setChannel('main');
	assert.deepEqual(page.take(), [{ action: 'fetch', channel: 'main' }]);
	page.g.setChannel('stable');
	assert.deepEqual(page.take(), [{ action: 'fetch', channel: 'main' }]);
	page.g.setChannel('nope');
	assert.deepEqual(page.take(), []);
});

test('the tab already listing releases is left as it is', () => {
	const page = loadPage();
	page.g.injectReleases([release('v2.0.0'), release('v1.0.0')], 'main');
	page.g.selectRelease(1);
	const items = page.items();
	page.g.setChannel('main');
	assert.equal(page.items()[0], items[0]);
	assert.equal(page.text('release-tag'), 'v1.0.0');
});

test('after an error the other tab is fetched, the list and the pane emptied', () => {
	const page = loadPage();
	page.g.injectReleases([release('v2.0.0')], 'main');
	page.g.injectError('boom');
	page.take();
	page.g.setChannel('dev');
	assert.deepEqual(page.take(), [{ action: 'fetch', channel: 'dev' }]);
	assert.deepEqual(page.$('release-list').children, []);
	assert.equal(page.$('release-tag').hidden, true);
	assert.equal(error(page), null);
	assert.equal(page.display('loading-overlay'), 'flex');
	const active = page.$('channel-toggle').children.filter((b) => b.classList.contains('active'));
	assert.equal(active[0].getAttribute('data-channel'), 'dev');
});

test('retry forgets the listed releases, so the same tab is fetched again', () => {
	const page = loadPage();
	page.g.injectReleases([release('v2.0.0')], 'main');
	page.take();
	page.g.retry();
	page.g.setChannel('main');
	assert.deepEqual(page.take(), [
		{ action: 'fetch', channel: 'main' },
		{ action: 'fetch', channel: 'main' }
	]);
	page.g.setInstallContext({});
	assert.deepEqual(
		page.$('release-list').children.map((li) => li.textContent),
		['No release']
	);
});

test('a tab click shows that channel', () => {
	const page = loadPage();
	page.g.injectReleases([release('v2.0.1-dev.1')], 'main');
	page.$('channel-toggle').children[1].click();
	assert.deepEqual(page.listed(), ['v2.0.1-dev.1']);
});

test('a preview fetches the API once, bounded by its own timeout', () => {
	const page = loadPage({ host: 'none' });
	page.advance(0);
	assert.equal(page.fetches.length, 1);
	assert.equal(page.fetches[0].url, API);
	assert.equal(page.fetches[0].init.signal.aborted, false);
	assert.deepEqual(page.delays().sort(), [15000, 45000]);
	page.advance(14999);
	assert.equal(page.fetches[0].init.signal.aborted, false);
	page.advance(1);
	assert.equal(page.fetches[0].init.signal.aborted, true);
});

test('a preview fetch answer lists the releases and disarms its timer', async () => {
	const page = loadPage({ host: 'none' });
	page.advance(0);
	page.fetches[0].resolve({ ok: true, json: () => [release('v2.0.0')] });
	await page.settle();
	assert.deepEqual(page.listed(), ['v2.0.0']);
	assert.deepEqual(page.delays(), []);
});

test('a preview tab switch fetches for that tab', async () => {
	const page = loadPage({ host: 'none' });
	page.g.setChannel('dev');
	page.advance(0);
	assert.equal(page.fetches.length, 1, 'the superseded first load never fetches');
	page.fetches[0].resolve({ ok: true, json: () => [release('v2.0.1-dev.1')] });
	await page.settle();
	assert.deepEqual(page.listed(), ['v2.0.1-dev.1']);
});

test('a preview answer that is no list is a parse error', async () => {
	const page = loadPage({ host: 'none' });
	page.advance(0);
	page.fetches[0].resolve({ ok: true, json: () => ({ message: 'x' }) });
	await page.settle();
	assert.equal(error(page), 'E-parse');
	assert.deepEqual(page.delays(), []);
});

test('a preview failure names the rate limit, else the network', async () => {
	const failures = [
		[(f) => f.resolve({ ok: false, status: 403 }), 'E-rate'],
		[(f) => f.resolve({ ok: false, status: 429 }), 'E-rate'],
		[(f) => f.resolve({ ok: false, status: 500 }), 'E-network'],
		[(f) => f.reject({ status: '403' }), 'E-network'],
		[(f) => f.reject(undefined), 'E-network'],
		[(f) => f.reject(new Error('offline')), 'E-network']
	];
	for (const [fail, text] of failures) {
		const page = loadPage({ host: 'none' });
		page.advance(0);
		fail(page.fetches[0]);
		await page.settle();
		assert.equal(error(page), text);
		assert.deepEqual(page.delays(), []);
	}
});

test('a superseded preview answer or failure changes nothing', async () => {
	for (const late of [
		(f) => f.resolve({ ok: true, json: () => [release('v1.0.0')] }),
		(f) => f.reject(new Error('late'))
	]) {
		const page = loadPage({ host: 'none' });
		page.advance(0);
		page.g.retry();
		late(page.fetches[0]);
		await page.settle();
		assert.deepEqual(page.listed(), []);
		assert.equal(error(page), null);
		assert.equal(page.display('loading-overlay'), 'flex');
		assert.deepEqual(page.delays().sort(), [15000, 45000], 'only the old fetch timer went');
	}
});

test('an engine without AbortController fetches without a signal', () => {
	const page = loadPage({ host: 'none', abort: false });
	page.advance(0);
	assert.deepEqual(plain(page.fetches[0].init), {});
	page.advance(15000);
	assert.equal(error(page), null);
});

test('an engine without fetch shows the network error', () => {
	const page = loadPage({ host: 'none', fetch: false });
	page.advance(0);
	assert.equal(error(page), 'E-network');
});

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

test('labels arriving late are applied after the earlier handler', () => {
	const seen = [];
	const page = loadPage({
		strings: null,
		beforeScript: (g) => {
			g.i18n_apply = (strings) => seen.push(strings);
		}
	});
	assert.equal(page.text('btn-github'), '');
	page.g._i18n_strings = STRINGS;
	page.g.i18n_apply(STRINGS);
	assert.equal(seen.length, 1);
	assert.equal(seen[0], STRINGS);
	assert.equal(page.text('btn-github'), 'View on GitHub');
	const alone = loadPage({ beforeScript: (g) => delete g.i18n_apply });
	alone.g.i18n_apply({});
	assert.equal(alone.text('btn-retry'), 'Retry');
});
