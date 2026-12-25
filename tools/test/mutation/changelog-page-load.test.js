// tools/test/mutation/changelog-page-load.test.js

/**
 * ==============================================================================
 * MODULE: Changelog Page Loading Unit Tests
 * DESCRIPTION:
 * The Versions page from its first line to a list or an error: host detection,
 * the channel it opens on, the injected lists and feeds, the watchdog and the
 * browser preview's own fetch.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { loadPage, release, plain, STRINGS } from './lib/changelog-dom.js';
import { INDEX, error, FEED } from './lib/changelog-feed.js';

const API = 'https://api.github.com/repos/adrienm7/ergopti/releases?per_page=20';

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
