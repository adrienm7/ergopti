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
 *    refused, so a broken map fails the build instead of dropping pages.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const repoPaths = require('../lib/repo-paths.cjs');
const { gitPaths } = require('../lib/git-paths.cjs');
const { publicFiles } = require('../build/build-site-static.cjs');

const tracked = gitPaths(repoPaths.REPO_ROOT, ['ls-files', '-z']);
const servedRoot = repoPaths.rel('site_static');
const today = tracked
	.filter((f) => f.startsWith(`${servedRoot}/`))
	.map((f) => f.slice(servedRoot.length + 1));
const generated = repoPaths.manifest.public.flatMap((e) => e.generated || []);

// 1. Today's URLs, exactly.
const urls = publicFiles(tracked).map((f) => f.url);
assert.deepEqual(urls, [...today, ...generated].sort(), 'the public map changes a published URL');
for (const url of ['CNAME', 'favicon.ico'])
	assert.ok(urls.includes(url), `${url} is not published at the root`);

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
assert.throws(() => publicFiles([...relocated, `${servedRoot}/CNAME`], twice), /published by both/);
assert.throws(
	() => publicFiles(tracked, { ...moved, public: [{ url: '', from: 'nope' }] }),
	/unknown path id/
);
assert.throws(() => publicFiles([], moved), /publishes no file/);

console.log(`site public map: ok (${urls.length} URLs)`);
