// tools/test/test-site-public-map.cjs

/**
 * ==============================================================================
 * MODULE: Site Public Map Test
 * DESCRIPTION:
 * The site publishes `.site-static/`, assembled from the `public` map of
 * manifest/paths.json (the site public tree builder). This gate proves
 * the map keeps every URL a folder move must not change:
 * 1. every tracked file the site publishes today keeps its URL, the CNAME
 *    and favicon at the root included, and nothing else is published;
 * 2. a folder moved with its map entry keeps the same URLs;
 * 3. two entries publishing one URL, an unknown id or an empty entry are
 *    refused, so a broken map fails the build instead of dropping pages;
 * 4. publicUrl, which the generators use to name a served file's URL, agrees
 *    with the published list and refuses a file the map does not serve;
 * 5. the layout editor's registry URL stays inside each deployed base path;
 * 6. every URL the corpus served before it took the module template still
 *    serves the file of the same name (an entry's path, with a * segment for
 *    the language, keeps them), and an invalid path is refused;
 * 7. the site's own folder URLs (#lib/publicRoot.js, which the site keyboard
 *    reads the layout registry, the archived layouts and the shared data
 *    through) are the URLs the public tree serves, also for a folder outside
 *    the static root, which a static-root prefix used to refuse;
 * 8. of the app, only what a page fetches is served (its windows, the locales,
 *    the model catalogue and the Lua the editor's exports run): the whole
 *    source tree of the drivers, tests included, once weighed 280 MB.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const repoPaths = require('../lib/repo-paths.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { entryFiles, publicFiles, publicUrl } = require('../build/site/build-site-static.cjs');

const tracked = gitPaths(repoPaths.REPO_ROOT, ['ls-files', '-z']);
const servedRoot = repoPaths.rel('site.assets');
const today = tracked
	.filter((f) => f.startsWith(`${servedRoot}/`))
	.map((f) => f.slice(servedRoot.length + 1));

// 1. Every entry publishes each tracked file of its folder under its prefix,
// nothing else is published, and the root files and every served folder keep
// a URL (the site build's file list is the end-to-end proof).
const files = publicFiles(tracked);
const urls = files.map((f) => f.url);
const expected = [];
const ids = repoPaths.resolveIds(repoPaths.manifest);
for (const entry of repoPaths.manifest.public) {
	const { inner } = entryFiles(entry, ids);
	const prefix = entry.url ? entry.url.replace(/\/?$/, '/') : '';
	for (const file of tracked) {
		const suffix = inner(file);
		if (suffix !== null) expected.push(prefix + suffix);
	}
	for (const name of entry.generated || []) expected.push(prefix + name);
}
assert.deepEqual(
	urls,
	[...new Set(expected)].sort(),
	'the public map publishes a file outside its entries'
);
for (const url of ['CNAME', 'favicon.ico'])
	assert.ok(urls.includes(url), `${url} is not published at the root`);
for (const id of ['site_img', 'site_media', 'site_documents', 'site_demo', 'layouts', 'corpus'])
	assert.ok(
		urls.some((u) => u.startsWith(`${repoPaths.rel(id).split('/').pop()}/`)),
		`the ${id} folder lost its URLs`
	);

// 2. A moved folder with its map entry keeps its URLs.
const moved = structuredClone(repoPaths.manifest);
moved.roots.zz_public = 'zz/public';
moved.public = [{ url: '', from: 'zz_public' }];
const relocated = tracked.map((f) =>
	f.startsWith(`${servedRoot}/`) ? `zz/public/${f.slice(servedRoot.length + 1)}` : f
);
assert.deepEqual(
	publicFiles(relocated, moved).map((f) => f.url),
	today.slice().sort(),
	'a moved public folder changes its URLs'
);

// 3. Refusals.
const twice = structuredClone(moved);
twice.public = [
	{ url: '', from: 'zz_public' },
	{ url: '', from: 'site.assets' }
];
// One relocated file also left at its old place: two entries publish its URL.
const clash = relocated.find((f) => f.startsWith('zz/public/')).slice('zz/public/'.length);
assert.throws(
	() => publicFiles([...relocated, `${servedRoot}/${clash}`], twice),
	/published by both/
);
assert.throws(
	() => publicFiles(tracked, { ...moved, public: [{ url: '', from: 'nope' }] }),
	/unknown path id/
);
assert.throws(() => publicFiles([], moved), /publishes no file/);

// 4. publicUrl names a URL the list publishes (the first entry's, when an
// entry keeps an old URL too), and nothing for an unserved file.
const urlsOf = new Map();
for (const { url, source } of files) urlsOf.set(source, [...(urlsOf.get(source) || []), url]);
for (const { source } of files.filter((f) => tracked.includes(f.source)).slice(0, 200))
	assert.ok(urlsOf.get(source).includes(publicUrl(source)), `${source} is served at another URL`);
assert.equal(publicUrl('zz/public/CNAME', moved), 'CNAME');
assert.throws(() => publicUrl('zz_unserved/x.txt'), /not published by the public map/);

// 5. The site's layout editor fetches the registry index from a published URL
// that stays inside each base path the site is deployed under (/ and /dev).
{
	const editor = repoPaths.rel('lab.ui', 'layout_editor', 'standalone.js');
	const source = require('node:fs').readFileSync(
		repoPaths.abs('lab.ui', 'layout_editor', 'standalone.js'),
		'utf8'
	);
	const climb = /const FOLDERS_BELOW_SITE_ROOT = (\d+);/.exec(source);
	const below = /const REGISTRY = new URL\('([^']+)', SITE_ROOT\)/.exec(source);
	assert.ok(climb && below, `${editor} declares no registry URL`);
	const registry = '../'.repeat(Number(climb[1])) + below[1];
	const page = publicUrl(editor).replace(/[^/]+$/, 'index.html');
	for (const base of ['/', '/dev/']) {
		const index = new URL(
			'index.json',
			new URL(registry, new URL(base + page, 'https://site.invalid'))
		);
		assert.ok(
			index.pathname.startsWith(base),
			`the editor's registry leaves the ${base} base path: ${index.pathname}`
		);
		const published = index.pathname.slice(base.length);
		assert.ok(
			urls.includes(published),
			`the editor's registry index ${published} is not published`
		);
	}
}

// 6. The corpus keeps every URL it served before its inside was reorganised,
// each from the file of the same name; a path that climbs, or a * folder
// holding generated files, is refused.
{
	const path = require('node:path');
	const former = require('./fixtures/corpus-former-urls.json').urls;
	assert.ok(former.length >= 60, 'the former corpus URL list lost its entries');
	const sourceOf = new Map(files.map((f) => [f.url, f.source]));
	for (const url of former) {
		const source = sourceOf.get(url);
		assert.ok(source, `the former corpus URL ${url} is no longer published`);
		assert.equal(path.posix.basename(source), path.posix.basename(url), `${url} serves ${source}`);
		assert.ok(source.startsWith(`${repoPaths.rel('corpus')}/`), `${url} serves ${source}`);
	}
	for (const bad of ['../x', 'a//b', 'a/', '.hidden', ''])
		assert.throws(
			() => entryFiles({ url: 'x', from: 'corpus', path: bad }, ids),
			/invalid path/,
			`the path « ${bad} » is accepted`
		);
	const starred = structuredClone(repoPaths.manifest);
	starred.public = [{ url: 'x', from: 'corpus.languages', path: '*/original', generated: ['a'] }];
	assert.throws(() => publicFiles(tracked, starred), /cannot hold generated files/);
}

// 7. The site's folder URLs agree with the files the public tree serves.
async function sitePublicRoots() {
	const { pathToFileURL } = require('node:url');
	const site = repoPaths.abs('site.lib', 'publicRoot.js');
	const { publicRoot } = await import(pathToFileURL(site).href);
	const manifest = repoPaths.manifest;
	for (const id of ['layouts.registry', 'ergopti.linux', 'lab.ui']) {
		const folder = repoPaths.rel(id);
		const file = tracked.find((f) => f.startsWith(`${folder}/`));
		assert.ok(file, `${folder} holds no tracked file`);
		const url = publicRoot(manifest, id);
		assert.equal(
			[url, file.slice(folder.length + 1)].filter(Boolean).join('/'),
			publicUrl(file),
			`the site reads ${id} at a URL the public tree does not serve`
		);
	}
	assert.ok(
		!repoPaths.rel('layouts.registry').startsWith(`${servedRoot}/`),
		'the registry is outside the static root, the case a prefix check refused'
	);
	const hidden = structuredClone(manifest);
	hidden.public = hidden.public.filter((entry) => entry.from !== 'layouts.registry');
	assert.throws(() => publicRoot(hidden, 'layouts.registry'), /is not public/);
}

// 8. The app's own files: what a page fetches, and no driver source or test.
{
	const locales = '/common/core/i18n/data/locales';
	const { url } = repoPaths.manifest.public.find((entry) => entry.url?.endsWith(locales));
	const folder = url.slice(0, -locales.length + 1);
	const app = urls.filter((address) => address.startsWith(folder));
	const stray = app.filter((address) =>
		/^(?!common\/|old\/)|^common\/.*(\.ahk$|\/tests\/)/.test(address.slice(folder.length))
	);
	assert.ok(app.length > 100, `the application's files are under ${folder}`);
	assert.deepEqual(stray, [], 'the site serves application files no page reads');
	const page = require('node:vm').createContext({});
	for (const script of ['lua_runner.js', '_generated/kbd_setup_stub.js'])
		require('node:vm').runInContext(
			require('node:fs').readFileSync(repoPaths.abs('lab.ui', 'layout_editor', script), 'utf8'),
			page
		);
	const { LayoutLuaRunner: runner, LayoutKbdSetupStub: stub } = page;
	for (const file of [
		...runner.MODULES.map(runner.modulePath),
		stub.path,
		'ai/data/models.json',
		...['en', 'fr'].map((locale) => `core/i18n/data/locales/${locale}.json`)
	])
		assert.ok(app.includes(`${folder}common/${file}`), `${file} is fetched, not served`);
}

sitePublicRoots().then(
	() => console.log(`site public map: ok (${urls.length} URLs)`),
	(err) => {
		console.error(err);
		process.exitCode = 1;
	}
);
