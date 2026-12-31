// tools/test/svelte-site/server/site-routes-pages.test.mjs

/**
 * ==============================================================================
 * MODULE: Route Data of the Product Pages
 * DESCRIPTION:
 * What the loads of the download, app, layout, comparison and developer pages
 * make of their readers, and which addresses they refuse.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { APP_ROUTE, headOf, importOf, loadRoute, PAGES } from '../support/site-route-doubles.mjs';

test('the frame of every page', async () => {
	for (const [copy, original] of [
		[false, null],
		[true, 'https://example.test']
	]) {
		const { load } = await loadRoute('routes/(site)/+layout.server.js', {
			'#lib/js/earlyPreferences.js': { earlyPreferencesScript: () => 'early' },
			'#lib/server/build.server.js': { IS_COPY: copy }
		});
		assert.deepEqual(load(), { early: 'early', original });
	}
	const root = await loadRoute('routes/+layout.server.js', {
		'#lib/server/build.server.js': { BASE: '/b' },
		'#site-seo/lib/statistics.js': { pageCounter: (seo, base) => [seo.origin, base] }
	});
	assert.deepEqual(root.load(), { counter: ['https://example.test', '/b'] });
});

test('the changelog lists each stable release by its day and tag', async () => {
	const release = { version: '3.1', tag: 'v3.1', date: '2026-02-03T09:00:00Z', prereleases: 2 };
	const { load } = await loadRoute(`${PAGES}/changelog/+page.server.js`, {
		[importOf(`${PAGES}/changelog/+page.server.js`, 'content/data/_history/site_history.json')]: {
			default: { releases: [release] }
		}
	});
	assert.deepEqual(load({ params: { lang: 'fr' } }), {
		head: headOf('fr', '/changelog', 'changelog'),
		releases: [
			{
				version: '3.1',
				anchor: 'v3.1',
				day: '2026-02-03',
				prereleases: 2,
				href: 'https://github.com/adrienm7/ergopti/releases/tag/v3.1'
			}
		]
	});
});

const SYSTEMS = ['windows', 'macos', 'linux', 'android', 'ios'];
const DOWNLOADS = Object.fromEntries(
	SYSTEMS.map((id) => [
		id,
		{ app: `${id}-app`, appFiles: [`${id}.bin`, 'other'], layout: `${id}-layout` }
	])
);
for (const id of ['android', 'ios']) Object.assign(DOWNLOADS[id], { optional: true, layout: null });
const downloads = {
	DOWNLOADS,
	INSTALL_COMMAND: 'install',
	UNINSTALL_COMMAND: 'remove',
	BREW_COMMAND: 'brew',
	OS_COMMAND: 'which',
	PRINTABLES: { full: 'f.pdf' },
	latestRelease: () => ({ version: '2', day: 'd' }),
	appDownloads: (language) => ['windows', 'linux', 'android'].map((id) => ({ id, language })),
	mainDownload: (language) => ['main', language],
	stageWord: (id, language) => (id === 'windows' ? null : `${id} stage ${language}`),
	linuxMethods: () => ['method'],
	distributionStyle: (methods) => `style of ${methods}`
};

test('the download page lists each system, the command for Linux alone', async () => {
	const { load } = await loadRoute(`${PAGES}/download/+page.server.js`, {
		'#lib/server/downloads.server.js': downloads
	});
	for (const [lang, address] of [
		['fr', 'https://example.test/fr/download'],
		[undefined, 'https://example.test/download']
	])
		assert.deepEqual(load({ params: { lang } }), {
			head: headOf(lang, '/download', 'download'),
			address,
			version: '2',
			day: 'd',
			main: ['main', lang],
			printables: [['full', 'f.pdf']],
			systems: [
				{ id: 'windows', language: lang, layout: 'windows-layout', command: null },
				{ id: 'linux', language: lang, layout: 'linux-layout', command: 'install' },
				{ id: 'android', language: lang, layout: null, command: null }
			]
		});
});

const SYSTEM_PAGE = `${PAGES}/download/[system]/+page.server.js`;

test('a system’s page has its file, its commands and on Linux its ways', async () => {
	const { load, entries } = await loadRoute(SYSTEM_PAGE, {
		'#lib/server/downloads.server.js': downloads,
		[importOf(SYSTEM_PAGE, 'content/data/catalog/shown_features.json')]: { android: ['a', 'b'] },
		'#lib/server/features.server.js': { shownFeatures: (...asked) => [asked] }
	});
	assert.deepEqual(
		entries(),
		SYSTEMS.flatMap((system) => [
			{ system, lang: undefined },
			{ system, lang: 'fr' }
		])
	);
	const commands = {
		unverified: 'xattr -dr com.apple.quarantine /Applications/Ergopti*.app',
		appimage: 'chmod +x linux.bin',
		keyboard: 'sudo usermod -aG input "$USER"',
		homebrew: 'brew',
		command: 'install',
		uninstall: 'remove',
		diagnose: 'install -s -- --diagnose'
	};
	assert.deepEqual(load({ params: { system: 'linux', lang: 'fr' } }), {
		head: headOf('fr', '/download/linux', 'download.systems.linux'),
		version: '2',
		day: 'd',
		system: 'linux',
		status: 'linux stage fr',
		kicker: null,
		file: {
			id: 'linux',
			href: 'linux-app',
			files: ['linux.bin', 'other'],
			optional: undefined,
			stage: 'linux stage fr'
		},
		hasLayout: true,
		features: null,
		commands,
		methods: ['method'],
		style: 'style of method',
		find: 'which'
	});
	const windows = load({ params: { system: 'windows' } });
	assert.equal(windows.methods, null);
	assert.equal(windows.style, null);
	assert.equal(windows.status, null);
	const android = load({ params: { system: 'android', lang: 'fr' } });
	assert.equal(android.kicker, 'fr:app.download.kicker');
	assert.equal(android.file.optional, true);
	assert.equal(android.file.stage, 'android stage fr');
	assert.equal(android.hasLayout, false);
	assert.equal(android.methods, null);
	const promise = 'fr:download.systems.android.features.items.private';
	assert.deepEqual(android.features, [
		[['a', 'b'], 'android', 'fr'],
		{
			id: 'private',
			name: `${promise}.title`,
			summary: `${promise}.text{"internet":"fr:phone.privacy.internet"}`
		}
	]);
	for (const system of ['beos', 'toString'])
		assert.throws(() => load({ params: { system } }), { status: 404 });
});

test('the settings page counts the settings of each area and system', async () => {
	const setting = (...available) => ({
		platforms: Object.fromEntries(
			['windows', 'macos', 'linux'].map((system) => [
				system,
				{ available: available.includes(system) }
			])
		)
	});
	const content = {
		counts: { settings: 40 },
		modules: [
			{ path: 'script.a', settings: [setting('windows', 'linux'), setting('windows')] },
			{ path: 'unknown.b', settings: [setting('macos')] },
			{ path: 'gestures', settings: [setting()] },
			{ path: 'script.c', settings: [setting('linux')] }
		]
	};
	const { load } = await loadRoute(`${PAGES}/${APP_ROUTE}/settings/+page.server.js`, {
		'#lib/server/data.server.js': { content },
		'#lib/server/languages.server.js': { appLanguages: () => ['a', 'b'] }
	});
	const page = load({ params: { lang: 'fr' } });
	assert.deepEqual(page.head, {
		language: 'fr',
		path: `/${APP_ROUTE}/settings`,
		title: 'fr:settings.title',
		description: 'fr:settings.description{"count":"#40","languages":2}'
	});
	assert.equal(page.count, 40);
	assert.deepEqual(page.languages, ['a', 'b']);
	assert.deepEqual(page.systems, ['windows', 'macos', 'linux']);
	const area = (id, windows = 0, macos = 0, linux = 0) => ({ id, windows, macos, linux });
	assert.deepEqual(page.areas, [
		area('script', 2, 0, 2),
		area('hotstrings'),
		area('llm'),
		area('metrics'),
		area('shortcuts'),
		area('layout'),
		area('gestures'),
		area('other', 0, 1)
	]);
});

test('the help page pairs each question with its longer answer', async () => {
	const { load } = await loadRoute(`${PAGES}/${APP_ROUTE}/help/+page.server.js`, {
		'#site-seo/lib/jsonld.js': { faqPage: (items) => ({ items }) }
	});
	const { head, questions } = load({ params: { lang: 'fr' } });
	const rows = [
		['internet', `/${APP_ROUTE}/ai`, 'ai.name'],
		['difference', '/ergopti', 'nav.layout'],
		['layout'],
		['speed'],
		['apps'],
		['systems', '/download', 'nav.download'],
		['price'],
		['rights', '/download', 'nav.download'],
		['remove', `/${APP_ROUTE}/settings`, 'settings.name']
	];
	const items = rows.map(([id]) => ({
		question: `fr:help.items.${id}.question`,
		answer: `fr:help.items.${id}.answer`
	}));
	assert.deepEqual(
		questions,
		rows.map(([id, route, label], i) => ({
			id,
			...items[i],
			more: route ? { route, label: `fr:${label}` } : null
		}))
	);
	assert.deepEqual(head, {
		...headOf('fr', `/${APP_ROUTE}/help`, 'help'),
		jsonld: [{ items }]
	});
});

test('the keys, actions and variables pages hand on what their readers say', async () => {
	const keys = await loadRoute(`${PAGES}/${APP_ROUTE}/keys/+page.server.js`, {
		'#lib/server/recommended.server.js': {
			tapHolds: () => 'holds',
			navigationLayer: (lang) => `layer ${lang}`,
			recommendedGestures: (lang) => `gestures ${lang}`
		}
	});
	assert.deepEqual(keys.load({ params: { lang: 'fr' } }), {
		head: headOf('fr', `/${APP_ROUTE}/keys`, 'keys'),
		tapHolds: 'holds',
		layer: 'layer fr',
		gestures: 'gestures fr'
	});
	const actions = await loadRoute(`${PAGES}/${APP_ROUTE}/actions/+page.server.js`, {
		'#lib/server/actions.server.js': {
			actionList: (lang) => ({ count: 3, parts: [lang] })
		}
	});
	assert.deepEqual(actions.load({ params: { lang: 'fr' } }), {
		head: {
			...headOf('fr', `/${APP_ROUTE}/actions`, 'actions'),
			description: 'fr:actions.description{"count":3}'
		},
		count: 3,
		parts: ['fr']
	});
	const variables = await loadRoute(
		`${PAGES}/${APP_ROUTE}/text-expansion/variables/+page.server.js`,
		{
			'#lib/server/template-variables.server.js': {
				templateList: (lang) => ({
					count: 4,
					families: lang,
					refusals: 'r',
					names: 'n',
					scripts: 's',
					hidden: 'h'
				})
			}
		}
	);
	assert.deepEqual(variables.load({ params: { lang: 'fr' } }), {
		head: {
			...headOf('fr', `/${APP_ROUTE}/text-expansion/variables`, 'variables'),
			description: 'fr:variables.description{"count":4}'
		},
		count: 4,
		families: 'fr',
		refusals: 'r',
		names: 'n',
		scripts: 's'
	});
});
