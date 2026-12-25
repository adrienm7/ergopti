// tools/test/svelte-site/lib/site-lib-navigation.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Library — Navigation, Public Root, Release Media, Stores
 * DESCRIPTION:
 * The routes of the header and footer and what a route id is, the public URL of
 * a repository folder, the files played from a release, and the site's stores.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { get } from 'svelte/store';

import { LIB, load, mockImport, run, test } from '../support/site-lib-loader.mjs';
import products from '../../../lib/products.cjs';

const navigation = await load('navigation.js');
const APP = products.name('app', 'route');

/** Each system's own download page. */
const DOWNLOAD_PAGES = {
	windows: '/download/windows',
	macos: '/download/macos',
	linux: '/download/linux'
};

/** The pages as every link must find them. */
const EXPECTED = {
	ROUTES: {
		home: '/',
		layout: '/ergopti',
		app: `/${APP}`,
		expansion: `/${APP}/text-expansion`,
		variables: `/${APP}/text-expansion/variables`,
		ai: `/${APP}/ai`,
		settings: `/${APP}/settings`,
		help: `/${APP}/help`,
		playground: '/playground',
		lab: '/lab',
		trainer: '/lab/ergotype',
		learn: '/learn',
		glossary: '/learn/glossary',
		blog: '/learn/blog',
		layouts: '/learn/layouts',
		compare: '/compare',
		compareApps: '/compare/apps',
		compareTrainers: '/compare/trainers',
		compareAnalyzers: '/compare/analyzers',
		compareOptimizers: '/compare/optimizers',
		compareEditors: '/compare/editors',
		compareExpanders: '/compare/text-expanders',
		compareRemappers: '/compare/remappers',
		download: '/download',
		downloadWindows: DOWNLOAD_PAGES.windows,
		downloadMacos: DOWNLOAD_PAGES.macos,
		downloadLinux: DOWNLOAD_PAGES.linux,
		developers: '/developers',
		accessibility: '/accessibility',
		notice: '/legal/notice',
		privacy: '/legal/privacy',
		licences: '/legal/licences',
		search: '/search',
		changelog: '/changelog',
		compromises: '/learn/blog/ergopti-known-compromises-in-key-placement',
		notFor: '/learn/blog/what-ergopti-is-not-built-for',
		scoring: '/learn/blog/how-ergopti-scores-a-layout'
	},
	DOWNLOAD_PAGES,
	HEADER: ['layout', 'app', 'lab', 'learn', 'compare', 'search'],
	FOOTER: [
		'layout',
		'app',
		'lab',
		'trainer',
		'playground',
		'download',
		'learn',
		'compare',
		'search',
		'developers',
		'changelog'
	],
	COMMUNITY: {
		github: 'https://github.com/adrienm7/ergopti',
		discord: 'https://discord.gg/ptxRzBqcQP'
	}
};

test('the routes, the header and the footer are these, frozen', () => {
	for (const [name, expected] of Object.entries(EXPECTED)) {
		assert.deepEqual(navigation[name], expected, name);
		assert.ok(Object.isFrozen(navigation[name]), name);
	}
});

test('the addresses outside the site', () => {
	const repository = 'https://github.com/adrienm7/ergopti';
	assert.equal(navigation.TRY_LAYOUT, '/lab/essayer?layout=ergopti');
	assert.equal(navigation.REPOSITORY, repository);
	assert.equal(navigation.ISSUES, `${repository}/issues`);
	assert.equal(navigation.LATEST_RELEASE, `${repository}/releases/latest`);
	assert.equal(
		navigation.RELEASE_API,
		'https://api.github.com/repos/adrienm7/ergopti/releases/latest'
	);
	assert.equal(navigation.DISCORD, 'https://discord.gg/ptxRzBqcQP');
});

test('legal pages are linked only once the publisher approved them', async () => {
	const facts = JSON.parse(fs.readFileSync(path.join(LIB, '../content/legal/facts.json'), 'utf8'));
	assert.equal(navigation.LEGAL_PUBLISHED, facts.reviewed);
	for (const [reviewed, pages] of [
		[false, ['accessibility']],
		[true, ['notice', 'privacy', 'licences', 'accessibility']]
	]) {
		mockImport('/lib/navigation.js', '../content/legal/facts.json', JSON.stringify({ reviewed }));
		const module = await load('navigation.js', { fresh: true });
		assert.equal(module.LEGAL_PUBLISHED, reviewed);
		assert.deepEqual(module.LEGAL, pages);
		assert.ok(Object.isFrozen(module.LEGAL));
	}
});

test('a route id is read without the folders its address does not have', () => {
	const { addressOf } = navigation;
	assert.equal(addressOf('/(site)/[[lang=language]]/ergopti'), '/ergopti');
	assert.equal(addressOf('/(site)/download'), '/download');
	assert.equal(addressOf('/(site)/[[lang=language]]'), '/');
	assert.equal(addressOf('/(site)'), '/');
	assert.equal(addressOf(null), '/');
	assert.equal(addressOf(undefined), '/');
	assert.equal(addressOf('/lab'), '/lab');
	assert.equal(addressOf('/x/(site)/a'), '/x/(site)/a');
});

test('each parameter of an address is replaced, an unknown one stays', () => {
	const { addressOf } = navigation;
	assert.equal(addressOf('/learn/[slug]/[page]', { slug: 'a', page: '2' }), '/learn/a/2');
	assert.equal(addressOf('/learn/[slug]'), '/learn/[slug]');
});

test('at a route, or below it', () => {
	const { isAt, isUnder } = navigation;
	assert.equal(isAt('/(site)/learn', '/learn'), true);
	assert.equal(isAt('/(site)/learn/blog', '/learn'), false);
	assert.equal(isUnder('/(site)/learn/blog', '/learn'), true);
	assert.equal(isUnder('/(site)/learn', '/learn'), false);
	assert.equal(isUnder('/(site)/learning', '/learn'), false);
	assert.equal(isUnder('/(site)/x/learn/a', '/learn'), false);
});

const root = await load('publicRoot.js');
const MANIFEST = {
	roots: {
		apps: 'apps',
		site: '{apps}/site',
		web: '{site}/web.x',
		deep: '{web.x}/deep',
		served: '{static}/img/logo',
		registry: 'store/layouts',
		other: 'store/layoutsmore',
		hidden: 'secret',
		bare: 'bare/inner'
	},
	anchors: { static: '{web}/static', 'web.x': 'w' },
	public: [
		{ from: 'registry', path: '*/x', url: 'star' },
		{ from: 'static', path: '', url: '' },
		{ from: 'registry', url: 'layouts' },
		{ from: 'apps', path: 'site', url: 'app-site' },
		{ from: 'bare', url: '' }
	]
};

test('a manifest path resolves its references', () => {
	assert.equal(root.manifestPath(MANIFEST, 'static'), 'apps/site/web.x/static');
	assert.equal(root.manifestPath(MANIFEST, 'deep'), 'w/deep');
	assert.throws(() => root.manifestPath(MANIFEST, 'nope'), {
		message: 'The manifest has no path nope'
	});
});

test('the public URL is that of the first entry publishing the folder', () => {
	const url = (id) => root.publicRoot(MANIFEST, id);
	assert.equal(url('served'), 'img/logo');
	assert.equal(url('static'), '');
	assert.equal(url('registry'), 'layouts');
	assert.equal(url('web'), 'app-site/web.x');
	assert.equal(url('bare'), '');
});

test('a folder no entry publishes is refused, a sibling with a longer name too', () => {
	assert.throws(() => root.publicRoot(MANIFEST, 'hidden'), {
		message: 'The hidden path is not public: secret'
	});
	assert.throws(() => root.publicRoot(MANIFEST, 'other'), {
		message: 'The other path is not public: store/layoutsmore'
	});
	const starred = {
		roots: { a: 'x/*', x: 'x' },
		anchors: {},
		public: [{ from: 'x', path: '*', url: 'u' }]
	};
	assert.throws(() => root.publicRoot(starred, 'a'), /not public/);
});

const media = await load('releaseMedia.js');
const PATHS = {
	release_media: { film: '{app.stem}-{layout.stem}.mp4', plain: 'a b.mp4', bad: 5 },
	release_download: 'https://dl/{tag}/{asset}'
};
const PRODUCTS = {
	products: {
		app: { current: { stem: 'App', empty: '', n: 3 } },
		layout: { current: { stem: 'L' } }
	}
};

test('an asset is named from the products', () => {
	assert.equal(media.releaseAsset(PATHS, PRODUCTS, 'film'), 'App-L.mp4');
	for (const [paths, id] of [
		[PATHS, 'nope'],
		[PATHS, 'bad'],
		[{}, 'film']
	])
		assert.throws(() => media.releaseAsset(paths, PRODUCTS, id), {
			message: `manifest/paths.json has no release medium ${id}`
		});
	for (const ref of ['app.none', 'app.empty', 'app.n', 'none.stem'])
		assert.throws(() => media.releaseAsset({ release_media: { m: `{${ref}}` } }, PRODUCTS, 'm'), {
			message: `manifest/products.json has no ${ref} for m`
		});
	assert.throws(() => media.releaseAsset({ release_media: { m: '{a.b}' } }, {}, 'm'), {
		message: 'manifest/products.json has no a.b for m'
	});
	assert.throws(
		() => media.releaseAsset({ release_media: { m: '{a.b}' } }, { products: { a: {} } }, 'm'),
		{ message: 'manifest/products.json has no a.b for m' }
	);
});

test('the download URL encodes the tag and the asset', () => {
	assert.equal(
		media.releaseMediaUrl(PATHS, PRODUCTS, 'plain', 'v/1'),
		'https://dl/v%2F1/a%20b.mp4'
	);
	for (const tag of ['', null, 3])
		assert.throws(() => media.releaseMediaUrl(PATHS, PRODUCTS, 'film', tag), {
			message: 'No release tag for film'
		});
	for (const template of [undefined, 5, 'x/{tag}', 'x/{asset}', ['{tag}', '{asset}']])
		assert.throws(
			() => media.releaseMediaUrl({ ...PATHS, release_download: template }, PRODUCTS, 'film', 'v'),
			{ message: 'manifest/paths.json release_download needs {tag} and {asset}' }
		);
});

test('a page plays the release file, or learns why not', () => {
	const source = (release) => media.releaseMediaSource(PATHS, PRODUCTS, 'film', release);
	assert.deepEqual(source(null), {
		src: null,
		reason: 'no release could be read for this channel'
	});
	const asked = [];
	const missing = { tag: 'v1', url: (name) => (asked.push(name), null) };
	assert.deepEqual(source(missing), { src: null, reason: 'release v1 has no App-L.mp4' });
	assert.deepEqual(asked, ['App-L.mp4']);
	assert.deepEqual(source({ tag: 'v1', url: () => 'u' }), {
		src: 'https://dl/v1/App-L.mp4',
		reason: null
	});
});

const stores = await load('stores_infos.js');
const { SITE_GEOMETRY } = await load('keyboard/siteGeometry.js');

test('the versions, newest first, and the layouts drawn', () => {
	assert.deepEqual(stores.versionsList, ['2.2', '2.1', '2.0', '1.1']);
	assert.equal(stores.latestVersion, '2.2');
	assert.equal(get(stores.version), '2.2');
	assert.deepEqual(stores.layoutsList, [
		{ id: 'ergopti', label: 'Ergopti' },
		{ id: 'bepo', label: 'Bépo' }
	]);
	for (const item of [stores.layoutsList, ...stores.layoutsList]) assert.ok(Object.isFrozen(item));
	assert.equal(get(stores.layout), 'ergopti');
	assert.equal(get(stores.layoutModels), undefined);
	assert.equal(stores.discordLink, navigation.DISCORD);
});

test('each keyboard of the pages starts as its page describes it', () => {
	const rows = {
		presentation: ['keyboard_presentation', 'no', SITE_GEOMETRY, 'Visuel', 'yes'],
		presentation_plus: ['keyboard_presentation_plus', 'yes', SITE_GEOMETRY, 'Visuel', 'yes'],
		reference: ['keyboard_reference', 'yes', 'ergodox', 'Visuel', 'yes'],
		frequences: ['keyboard_frequences', 'no', SITE_GEOMETRY, 'Primary', 'freq'],
		roulements: ['keyboard_roulements', 'no', SITE_GEOMETRY, 'Visuel', 'no'],
		controle: ['keyboard_controle', 'no', 'ergodox', 'Ctrl', 'yes'],
		raccourcis_ergodox: ['keyboard_raccourcis_ergodox', 'no', 'ergodox', 'Ctrl', 'yes'],
		symboles: ['keyboard_symboles', 'no', SITE_GEOMETRY, 'AltGr', 'no'],
		rangee_milieu: ['keyboard_rangee_milieu', 'no', SITE_GEOMETRY, 'Visuel', 'ergopti']
	};
	for (const [name, [emplacement, plus, type, layer, color]] of Object.entries(rows))
		assert.deepEqual(get(stores[name]), { emplacement, plus, type, layer, color }, name);
});

await run('site-lib-navigation');
