// tools/test/svelte-site/lib/site-lib-releases.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Library — Releases And Channel
 * DESCRIPTION:
 * Which release channel an address installs from (isDev.js), and the release
 * getGitHubRelease.js reads for it, with a fake GitHub and no network.
 * ==============================================================================
 */

import assert from 'node:assert/strict';

import { load, run, test } from '../support/site-lib-loader.mjs';
import products from '../../../lib/products.cjs';

const isDev = await load('js/isDev.js');
const API = 'https://api.github.com/repos/adrienm7/ergopti';
const PAGE = 'https://github.com/adrienm7/ergopti/releases';

/** Puts the visitor at an address; no argument means no browser. */
function visit(pathname, hostname = 'ergopti.fr') {
	if (pathname === undefined) delete globalThis.window;
	else globalThis.window = { location: { pathname, hostname } };
}

/** Answers the version files by URL, recording every request. */
function serveVersions(files) {
	const requests = [];
	globalThis.XMLHttpRequest = class {
		open(method, url, asynchronous) {
			requests.push([method, url, asynchronous]);
			if (files[url] === 'throw') throw new Error('blocked');
			this.url = url;
		}
		send(body) {
			assert.equal(body, null);
			const file = files[this.url];
			this.status = file?.status ?? (file === undefined ? 404 : 200);
			this.responseText = typeof file?.text === 'string' ? file.text : JSON.stringify(file);
		}
	};
	return requests;
}

const CANDIDATES = [
	'/version.json',
	'/static/version.json',
	'/build/_app/version.json',
	'/_app/version.json'
];

test('outside a browser the site is the stable one', () => {
	visit();
	assert.equal(isDev.detectDev(), false);
	assert.equal(isDev.branchForInstall(), 'main');
});

test('the /dev folder is the dev site, a longer name is not', () => {
	for (const pathname of ['/dev', '/dev/', '/dev/ergopti']) {
		visit(pathname);
		assert.equal(isDev.detectDev(), true, pathname);
		assert.equal(isDev.branchForInstall(), 'dev', pathname);
	}
	for (const pathname of ['/', '/developers', '/x/dev']) {
		visit(pathname);
		assert.equal(isDev.detectDev(), false, pathname);
		assert.equal(isDev.branchForInstall(), 'main', pathname);
	}
});

test('a local server is a dev site; its version files name the branch', () => {
	for (const host of ['localhost', '127.0.0.1']) {
		visit('/', host);
		assert.equal(isDev.detectDev(), true);
		const requests = serveVersions({ '/version.json': { branch: 'feature' } });
		assert.equal(isDev.branchForInstall(), 'feature');
		assert.deepEqual(requests, [['GET', '/version.json', false]]);
	}
});

test('with no readable version file every candidate is tried, then dev', () => {
	visit('/', 'localhost');
	const requests = serveVersions({});
	assert.equal(isDev.branchForInstall(), 'dev');
	assert.deepEqual(
		requests,
		CANDIDATES.map((url) => ['GET', url, false])
	);
});

test('a refused, broken or silent version file leaves the word to the next', () => {
	visit('/', 'localhost');
	const later = { branch: 'later' };
	for (const first of [
		'throw',
		{ status: 500, text: '{"branch":"wrong"}' },
		{ text: '{' },
		{ branch: 5 },
		{ branch: '' },
		{ version: 1700000000 },
		{ version: '1700000000' }
	]) {
		serveVersions({ '/version.json': first, '/static/version.json': later });
		assert.equal(isDev.branchForInstall(), 'later', JSON.stringify(first));
	}
	serveVersions({ '/version.json': { version: '2.0-dev' }, '/static/version.json': later });
	assert.equal(isDev.branchForInstall(), 'dev');
});

test('the default export carries both functions', () => {
	assert.deepEqual(isDev.default, {
		detectDev: isDev.detectDev,
		branchForInstall: isDev.branchForInstall
	});
});

/** A fake GitHub: URL to body, or to {ok: false, body}. */
function github(routes) {
	const requests = [];
	globalThis.fetch = async (url) => {
		requests.push(url);
		// A paging that never ends must fail here, not fill the memory.
		if (requests.length > 10) process.exit(1);
		if (!Object.hasOwn(routes, url)) throw new Error(`unexpected ${url}`);
		const route = routes[url];
		if (route?.ok === false) return { ok: false, json: async () => route.body };
		return { ok: true, json: async () => route };
	};
	return requests;
}

const releases = () => load('js/getGitHubRelease.js', { fresh: true });
const page = (n) => `${API}/releases?per_page=100&page=${n}`;
const asset = (name) => ({ name, browser_download_url: `https://dl/${name}` });
const pre = (tag, day, extra = {}) => ({
	tag_name: tag,
	prerelease: true,
	draft: false,
	published_at: `2026-01-${day}T00:00:00Z`,
	assets: [asset(`${tag}.zip`)],
	...extra
});

test('production reads the latest stable release once', async () => {
	visit('/');
	const module = await releases();
	const requests = github({
		[`${API}/releases/latest`]: {
			tag_name: 'v2',
			prerelease: false,
			assets: [asset('a'), asset('b')]
		}
	});
	for (let call = 0; call < 2; call++) {
		const release = await module.getRelease();
		assert.equal(release.tag, 'v2');
		assert.equal(release.url('a'), 'https://dl/a');
		assert.equal(release.url('b'), 'https://dl/b');
		assert.equal(release.url('c'), null);
	}
	assert.deepEqual(requests, [`${API}/releases/latest`]);
});

test('a refused, prerelease or unreadable stable answer is no release, asked once', async () => {
	visit('/');
	const good = { tag_name: 'v2', prerelease: false, assets: [] };
	for (const route of [{ ok: false, body: good }, { ...good, prerelease: true }, null]) {
		const module = await releases();
		const requests = github({ [`${API}/releases/latest`]: route });
		assert.equal(await module.getRelease(), null);
		assert.equal(await module.getRelease(), null);
		assert.equal(requests.length, 1);
	}
	const module = await releases();
	let asked = 0;
	globalThis.fetch = async () => {
		asked += 1;
		throw new Error('offline');
	};
	assert.equal(await module.getRelease(), null);
	assert.equal(await module.getRelease(), null);
	assert.equal(asked, 1);
});

test('dev takes the newest published prerelease, never a draft or a stable one', async () => {
	visit('/dev/');
	for (const order of [
		[pre('old', '01'), pre('new', '05')],
		[pre('new', '05'), pre('old', '01')]
	]) {
		const module = await releases();
		const requests = github({
			[page(1)]: [
				pre('draft', '09', { draft: true }),
				{ tag_name: 'stable', prerelease: false, assets: [] },
				...order
			]
		});
		const release = await module.getRelease();
		assert.equal(release.tag, 'new');
		assert.equal(release.url('new.zip'), 'https://dl/new.zip');
		assert.deepEqual(requests, [page(1)]);
	}
	const module = await releases();
	github({ [page(1)]: [pre('first', '03'), pre('second', '03')] });
	assert.equal((await module.getRelease()).tag, 'first');
});

test('dev reads further pages only while a page is full', async () => {
	visit('/dev');
	const filler = (count) =>
		Array.from({ length: count }, (_, i) => ({ tag_name: `s${i}`, prerelease: false }));
	const module = await releases();
	const requests = github({ [page(1)]: filler(100), [page(2)]: [pre('p', '02')] });
	assert.equal((await module.getRelease()).tag, 'p');
	assert.deepEqual(requests, [page(1), page(2)]);

	const short = await releases();
	const once = github({ [page(1)]: [pre('p', '02'), ...filler(98)] });
	assert.equal((await short.getRelease()).tag, 'p');
	assert.deepEqual(once, [page(1)]);
});

test('dev with no prerelease has no release', async () => {
	visit('/dev');
	const module = await releases();
	const requests = github({ [page(1)]: [] });
	assert.equal(await module.getRelease(), null);
	assert.equal(await module.getRelease(), null);
	assert.equal(requests.length, 1);
});

test('one doubtful entry refuses the whole dev answer', async () => {
	visit('/dev');
	const good = pre('good', '02');
	const doubts = {
		'a refused page': { ok: false, body: [good] },
		'a page that is not a list': new Set([good]),
		'an empty entry': [good, null],
		'a tag that is no text': [good, pre('x', '01', { tag_name: 7 })],
		'a repeated tag': [good, good],
		'a date that is no text': [good, pre('x', '01', { published_at: 2020 })],
		'a date that is no date': [good, pre('x', '01', { published_at: 'soon' })]
	};
	for (const [name, answer] of Object.entries(doubts)) {
		const module = await releases();
		github({ [page(1)]: answer, [page(2)]: [] });
		assert.equal(await module.getRelease(), null, name);
	}
});

test('a missing asset leads to the page that lists it', async () => {
	const module = await releases();
	assert.equal(
		module.LINUX_APPIMAGE_ASSET,
		`${products.name('app', 'asset_stem')}-x86_64.AppImage`
	);
	assert.equal(module.RELEASES_PAGE, PAGE);
	assert.equal(module.assetUrlOrPage(null, 'a'), PAGE);
	assert.equal(module.assetUrlOrPage(undefined, 'a'), PAGE);
	const release = { tag: 'v 1/2', url: (name) => (name === 'a' ? 'https://dl/a' : null) };
	assert.equal(module.assetUrlOrPage(release, 'a'), 'https://dl/a');
	assert.equal(module.assetUrlOrPage(release, 'b'), `${PAGE}/tag/v%201%2F2`);
});

test('raw files come from the branch of the channel', async () => {
	const module = await releases();
	const raw = 'https://raw.githubusercontent.com/adrienm7/ergopti';
	visit('/');
	assert.equal(module.getRawUrl('a/b.sh'), `${raw}/main/a/b.sh`);
	visit('/dev');
	assert.equal(module.getRawUrl('a/b.sh'), `${raw}/dev/a/b.sh`);
});

await run('site-lib-releases');
