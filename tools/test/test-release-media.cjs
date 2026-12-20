// tools/test/test-release-media.cjs

/**
 * ==============================================================================
 * MODULE: Release Media Gate
 * DESCRIPTION:
 * The files the site plays from a GitHub release (manifest/paths.json
 * release_media) are named once: the release job uploads, the publication
 * requires and the page plays the name the site's releaseMedia.js derives
 * from the products manifest. This checks the resolver on fixed manifests
 * (a renamed product renames the film, an unknown medium or field and a
 * template without its tag fail) and that the CLI the workflows call agrees
 * with it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { pathToFileURL } = require('node:url');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/products.cjs');

(async () => {
	const { releaseAsset, releaseMediaSource, releaseMediaUrl } = await import(
		pathToFileURL(repoPaths.abs('site.lib', 'releaseMedia.js')).href
	);
	const paths = {
		release_download: 'https://example.test/releases/download/{tag}/{asset}',
		release_media: { film: '{app.asset_stem}-promo.mp4' }
	};
	const named = (stem) => ({ products: { app: { current: { asset_stem: stem } } } });

	assert.equal(releaseAsset(paths, named('Renamed'), 'film'), 'Renamed-promo.mp4');
	assert.equal(
		releaseMediaUrl(paths, named('Renamed'), 'film', 'v1.2.3-dev.4'),
		'https://example.test/releases/download/v1.2.3-dev.4/Renamed-promo.mp4'
	);
	assert.match(releaseMediaUrl(paths, named('A b'), 'film', 'v1'), /\/A%20b-promo\.mp4$/);
	assert.throws(() => releaseAsset(paths, named('X'), 'other'), /no release medium other/);
	assert.throws(() => releaseAsset(paths, named(''), 'film'), /no app\.asset_stem/);
	assert.throws(() => releaseMediaUrl(paths, named('X'), 'film', ''), /No release tag/);
	assert.throws(
		() =>
			releaseMediaUrl(
				{ ...paths, release_download: 'https://x/{asset}' },
				named('X'),
				'film',
				'v1'
			),
		/needs \{tag\} and \{asset\}/
	);

	// The page's two states: a release with the film plays it, and no release
	// or a release without the film (a dev build, an older release) keeps the
	// poster with the reason to log.
	const carrying = (tag, names) => ({ tag, url: (name) => (names.includes(name) ? 'x' : null) });
	assert.deepEqual(releaseMediaSource(paths, named('E'), 'film', carrying('v2', ['E-promo.mp4'])), {
		src: 'https://example.test/releases/download/v2/E-promo.mp4',
		reason: null
	});
	assert.deepEqual(releaseMediaSource(paths, named('E'), 'film', carrying('v1', ['E.exe'])), {
		src: null,
		reason: 'release v1 has no E-promo.mp4'
	});
	assert.deepEqual(releaseMediaSource(paths, named('E'), 'film', null), {
		src: null,
		reason: 'no release could be read for this channel'
	});

	// The committed manifests name the film from the application's asset stem.
	const film = releaseAsset(repoPaths.manifest, products.manifest, 'promo_film');
	assert.ok(film.startsWith(products.name('app', 'asset_stem')), film);
	const url = releaseMediaUrl(repoPaths.manifest, products.manifest, 'promo_film', 'v1.0.0');
	assert.ok(url.startsWith('https://github.com/') && url.endsWith(`/v1.0.0/${film}`), url);

	const cli = spawnSync(
		process.execPath,
		[repoPaths.abs('tools.ci', 'release-media.cjs'), 'asset', 'promo_film'],
		{ encoding: 'utf8' }
	);
	assert.equal(cli.status, 0, cli.stderr);
	assert.equal(cli.stdout.trim(), film);
	const unknown = spawnSync(
		process.execPath,
		[repoPaths.abs('tools.ci', 'release-media.cjs'), 'asset', 'nothing'],
		{ encoding: 'utf8' }
	);
	assert.equal(unknown.status, 1, 'an unknown medium fails the workflow step');
	console.log(`release media: ok (${film})`);
})().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
