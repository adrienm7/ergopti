// tools/test/svelte-site/lib/site-lib-release.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Release, Path and Frame Behavior
 * DESCRIPTION:
 * The address of a release medium, the public address of a folder of the
 * repository, the theme handed to a frame and the sharing picture.
 * ==============================================================================
 */

import { platformGeometry } from '@ergopti/keyviz';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import products from '#manifest/products.json' with { type: 'json' };
import { SITE, openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';

const PRODUCTS = { products: { app: { current: { name: 'Ergo', version: '', size: 3 } } } };
const paths = {
	release_media: {
		setup: '{app.name}-setup.exe',
		bad: 3,
		gone: '{app.nothing}',
		unset: '{app.version}',
		sized: '{app.size}',
		other: '{no.name}'
	},
	release_download: 'https://x.test/{tag}/{asset}'
};

const APP = products.products.app.current.display;

/** The address of a release medium. */
async function releases(site) {
	const { releaseAsset, releaseMediaUrl } = await site.import('lib/releaseMedia.js');
	assert.equal(releaseAsset(paths, PRODUCTS, 'setup'), 'Ergo-setup.exe');
	assert.throws(() => releaseAsset(paths, PRODUCTS, 'none'), {
		message: 'manifest/paths.json has no release medium none'
	});
	assert.throws(() => releaseAsset({}, PRODUCTS, 'setup'), /no release medium setup/);
	assert.throws(() => releaseAsset(paths, PRODUCTS, 'bad'), /no release medium bad/);
	for (const [id, what] of [
		['gone', 'app.nothing'],
		['unset', 'app.version'],
		['sized', 'app.size'],
		['other', 'no.name']
	])
		assert.throws(() => releaseAsset(paths, PRODUCTS, id), {
			message: `manifest/products.json has no ${what} for ${id}`
		});
	assert.throws(() => releaseAsset(paths, {}, 'setup'), /no app\.name for setup/);
	const bare = { products: { app: {} } };
	assert.throws(() => releaseAsset(paths, bare, 'setup'), /no app\.name for setup/);
	assert.equal(
		releaseMediaUrl(paths, PRODUCTS, 'setup', 'v 1'),
		'https://x.test/v%201/Ergo-setup.exe'
	);
	const spaced = { products: { app: { current: { name: 'A B' } } } };
	assert.equal(releaseMediaUrl(paths, spaced, 'setup', 'v1'), 'https://x.test/v1/A%20B-setup.exe');
	for (const tag of ['', undefined, 3])
		assert.throws(() => releaseMediaUrl(paths, PRODUCTS, 'setup', tag), {
			message: 'No release tag for setup'
		});
	for (const template of [undefined, 3, 'x/{tag}', 'x/{asset}'])
		assert.throws(
			() => releaseMediaUrl({ ...paths, release_download: template }, PRODUCTS, 'setup', 'v1'),
			{ message: 'manifest/paths.json release_download needs {tag} and {asset}' }
		);
}

/** The public address of a folder. */
async function folders(site) {
	const { manifestPath, publicRoot } = await site.import('lib/publicRoot.js');
	const manifest = {
		roots: {
			app: '{base}/ui',
			site: 'web',
			assets: 'web/static',
			deep: 'web/static/a/b',
			lone: 'x'
		},
		anchors: { base: 'apps/x', 'a.b': 'dotted', nested: '{a.b}/y' },
		public: [
			{ from: 'base', url: 'many', path: 'ui/*' },
			{ from: 'site', url: 'files', path: 'static' },
			{ from: 'base', url: '', path: '' },
			{ from: 'site', url: 'web' }
		]
	};
	assert.equal(manifestPath(manifest, 'app'), 'apps/x/ui');
	assert.equal(manifestPath(manifest, 'nested'), 'dotted/y');
	assert.throws(() => manifestPath(manifest, 'no'), { message: 'The manifest has no path no' });
	assert.equal(publicRoot(manifest, 'app'), 'ui');
	assert.equal(publicRoot(manifest, 'assets'), 'files');
	assert.equal(publicRoot(manifest, 'deep'), 'files/a/b');
	assert.equal(publicRoot(manifest, 'site'), 'web');
	assert.equal(publicRoot(manifest, 'base'), '');
	assert.throws(() => publicRoot(manifest, 'lone'), { message: 'The lone path is not public: x' });
	// A sibling whose name starts alike is another folder.
	const sibling = {
		roots: { a: 'webby', b: 'web' },
		anchors: {},
		public: [{ from: 'b', url: 'u' }]
	};
	assert.throws(() => publicRoot(sibling, 'a'), /not public/);
}

/** The theme handed to a frame. */
async function themes(site) {
	const theme = await site.import('lib/js/frameTheme.js');
	assert.equal(theme.THEME_MESSAGE, 'ergopti-theme');
	assert.equal(theme.THEME_STORAGE_KEY, 'ergopti.studio.theme');
	assert.deepEqual([...theme.THEME_CHOICES], ['system', 'light', 'dark']);
	assert.ok(Object.isFrozen(theme.THEME_CHOICES));
	for (const choice of theme.THEME_CHOICES) assert.equal(theme.readThemeChoice(choice), choice);
	for (const saved of [null, undefined, '', 'blue'])
		assert.equal(theme.readThemeChoice(saved), 'system');
	const posted = [];
	const frame = { contentWindow: { postMessage: (...args) => posted.push(args) } };
	globalThis.location = { origin: 'https://site.test' };
	theme.sendTheme(frame, 'dark');
	theme.sendTheme({ contentWindow: null }, 'dark');
	assert.deepEqual(posted, [[{ type: 'ergopti-theme', theme: 'dark' }, 'https://site.test']]);
	assert.throws(() => theme.sendTheme(frame, 'blue'), {
		message: 'frame theme: unknown theme blue'
	});
}

/** The sharing picture and the drawn keyboard. */
async function pictures(site) {
	const { shareImages } = await site.import('lib/js/shareImage.js');
	const { LANGUAGES } = await site.import('lib/i18n/languages.js');
	assert.ok(Object.isFrozen(shareImages));
	assert.deepEqual(Object.keys(shareImages), LANGUAGES, 'one picture for each language');
	const pictures = JSON.parse(fs.readFileSync(path.join(SITE, 'lib', 'share-image.json'), 'utf8'));
	for (const [language, { alt, ...rest }] of Object.entries(shareImages)) {
		const picture = pictures[language];
		assert.ok(Object.isFrozen(shareImages[language]));
		assert.ok(alt.length > 0 && !/\{\w/.test(alt), alt);
		assert.deepEqual(rest, { path: picture.path, width: 1280, height: 640, type: 'image/png' });
		assert.equal(alt, picture.alt.replaceAll('{@app}', APP));
	}
	assert.equal(new Set(Object.values(pictures).map(({ path: at }) => at)).size, LANGUAGES.length);

	const { SITE_GEOMETRY } = await site.import('lib/keyboard/siteGeometry.js');
	assert.deepEqual(SITE_GEOMETRY, platformGeometry('macos'));
	assert.notDeepEqual(SITE_GEOMETRY, platformGeometry('windows'), 'the two differ');
}

await run('site release', async () => {
	const site = openSite();
	await releases(site);
	await folders(site);
	await themes(site);
	await pictures(site);
});
