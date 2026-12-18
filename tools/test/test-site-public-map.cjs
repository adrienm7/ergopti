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
 *    with the published list and refuses a file the map does not serve.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const repoPaths = require('../lib/repo-paths.cjs');
const { gitPaths } = require('../lib/git-paths.cjs');
const { publicFiles, publicUrl } = require('../build/build-site-static.cjs');

const tracked = gitPaths(repoPaths.REPO_ROOT, ['ls-files', '-z']);
const servedRoot = repoPaths.rel('site_static');
const today = tracked
	.filter((f) => f.startsWith(`${servedRoot}/`))
	.map((f) => f.slice(servedRoot.length + 1));

// 1. Every entry publishes each tracked file of its folder under its prefix,
// nothing else is published, and the root files and every served folder keep
// a URL (the site build's file list is the end-to-end proof).
const files = publicFiles(tracked);
const urls = files.map((f) => f.url);
const expected = [];
for (const entry of repoPaths.manifest.public) {
	const from = repoPaths.rel(entry.from);
	const prefix = entry.url ? entry.url.replace(/\/?$/, '/') : '';
	for (const file of tracked)
		if (file.startsWith(`${from}/`)) expected.push(prefix + file.slice(from.length + 1));
	for (const name of entry.generated || []) expected.push(prefix + name);
}
assert.deepEqual(urls, expected.sort(), 'the public map publishes a file outside its entries');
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
	{ url: '', from: 'site_static' }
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

// 4. publicUrl names the URL the list publishes, and nothing for an unserved file.
for (const { url, source } of files.filter((f) => tracked.includes(f.source)).slice(0, 200))
	assert.equal(publicUrl(source), url, `${source} is served at another URL`);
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
	const match = /const REGISTRY = new URL\('([^']+)', location\.href\)/.exec(source);
	assert.ok(match, `${editor} declares no registry URL`);
	const page = publicUrl(editor).replace(/[^/]+$/, 'index.html');
	for (const base of ['/', '/dev/']) {
		const index = new URL(
			'index.json',
			new URL(match[1], new URL(base + page, 'https://site.invalid'))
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

console.log(`site public map: ok (${urls.length} URLs)`);
