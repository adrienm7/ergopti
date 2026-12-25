// tools/test/svelte-site/server/site-routes-pages-app.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Product Page Loads
 * DESCRIPTION:
 * What the download, layout and application pages hand to their page, the data
 * readers replaced by recording doubles.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
	at,
	head,
	i18n,
	kit,
	base,
	call,
	plainHead,
	families,
	catalogue
} from '../support/site-page-doubles.mjs';
import { headDouble, i18nDouble, loadSite } from '../support/site-routes-loader.mjs';
import { up } from '../support/site-specifiers.mjs';
import products from '../../../lib/products.cjs';

const APP = products.name('app', 'route');

/** The downloads module's exports, as doubles. */
const downloads = {
	DOWNLOADS: {
		windows: { app: 'w.exe', appFiles: ['w.exe'], layout: 'wl' },
		macos: { app: 'm', appFiles: ['.zip'], layout: 'ml' },
		linux: { app: 'l', appFiles: ['l.AppImage', 'no'], layout: 'll' }
	},
	INSTALL_COMMAND: 'install-me',
	OS_COMMAND: 'which-os',
	BREW_COMMAND: 'brew-me',
	UNINSTALL_COMMAND: 'remove-me',
	PRINTABLES: { card: 'card.pdf' },
	appDownloads: (lang) => [
		{ id: 'linux', lang },
		{ id: 'windows', lang }
	],
	latestRelease: () => ({ version: '3.0', day: '2026-02-03' }),
	linuxMethods: () => ['deb'],
	distributionStyle: (methods) => `style:${methods.join()}`
};

test('the download page lists each system with the layout file, at its address', async () => {
	const page = await loadSite(at('download/'), {
		...base,
		'#lib/server/downloads.server.js': downloads
	});
	const expected = (lang, address) => ({
		head: plainHead(lang, '/download', 'download'),
		address,
		version: '3.0',
		day: '2026-02-03',
		printables: [['card', 'card.pdf']],
		systems: [
			{ id: 'linux', lang, layout: 'll', command: 'install-me' },
			{ id: 'windows', lang, layout: 'wl', command: null }
		]
	});
	assert.deepEqual(page.load({ params: {} }), expected(undefined, 'https://example.test/download'));
	assert.deepEqual(
		page.load({ params: { lang: 'fr' } }),
		expected('fr', 'https://example.test/fr/download')
	);
});

test('a system page gives its file and commands, and Linux its ways to install', async () => {
	const page = await loadSite(at('download/[system]/'), {
		...base,
		...kit,
		'#lib/server/downloads.server.js': downloads
	});
	const commands = {
		unverified: 'xattr -dr com.apple.quarantine /Applications/Ergopti*.app',
		appimage: 'chmod +x l.AppImage',
		keyboard: 'sudo usermod -aG input "$USER"',
		homebrew: 'brew-me',
		command: 'install-me',
		uninstall: 'remove-me',
		diagnose: 'install-me -s -- --diagnose'
	};
	const common = (system, lang) => ({
		head: plainHead(lang, `/download/${system}`, `download.systems.${system}`),
		version: '3.0',
		day: '2026-02-03',
		system,
		commands,
		find: 'which-os'
	});
	assert.deepEqual(page.load({ params: { system: 'linux', lang: 'fr' } }), {
		...common('linux', 'fr'),
		file: { href: 'l', names: ['l.AppImage', 'no'] },
		methods: ['deb'],
		style: 'style:deb'
	});
	assert.deepEqual(page.load({ params: { system: 'windows' } }), {
		...common('windows', undefined),
		file: { href: 'w.exe', names: ['w.exe'] },
		methods: null,
		style: null
	});
	for (const system of ['bsd', 'toString'])
		assert.throws(() => page.load({ params: { system } }), { status: 404 });
	assert.deepEqual(
		page.entries(),
		['windows', 'macos', 'linux'].flatMap((system) => [
			{ system, lang: undefined },
			{ system, lang: 'fr' }
		])
	);
});

test('the layout page compares the layout with AZERTY and the best of the others', async () => {
	const ranked = [
		'ergopti',
		'optimot',
		'ergol',
		'bepo',
		'colemak_dh',
		'dvorak',
		'qwerty',
		'azerty'
	];
	const jsonld = await loadSite(at('ergopti/'), {
		...base,
		'#site-seo/lib/jsonld.js': { softwareApplication: (seo, node) => ({ seo, node }) },
		'#lib/server/board-layers.server.js': { layeredBoard: call('layers') },
		'#lib/server/data.server.js': {
			best: (corpus, id, ids) => ({ corpus, ids, of: id }),
			fingerShares: call('fingers'),
			homeRow: call('home'),
			keysTyping: (layer, text) => `${layer}/${text}`,
			layoutVersion: '9.9',
			ranking: call('ranking'),
			referenceHomeRow: call('theirs'),
			versus: (corpus, id, other) => ({ corpus, other, of: id })
		}
	});
	const corpus = 'fr_wikipedia_1m';
	assert.deepEqual(jsonld.load({ params: { lang: 'fr' } }), {
		head: {
			...plainHead('fr', '/ergopti', 'layout'),
			jsonld: [
				{
					seo: headDouble.seo,
					node: {
						name: 'fr:products.layout',
						description: 'fr:layout.description',
						path: '/ergopti',
						category: 'UtilitiesApplication',
						operatingSystem: 'Windows, macOS, Linux'
					}
				}
			]
		},
		board: { name: 'layers', args: ['fr'] },
		version: '9.9',
		measures: ['home_row', 'sfb', 'distance', 'redirect'].map((id) => ({
			id,
			corpus,
			other: 'azerty',
			of: id
		})),
		homeRows: {
			ours: { name: 'home', args: [] },
			theirs: { name: 'theirs', args: ['azerty'] }
		},
		fingers: { name: 'fingers', args: [corpus, ['ergopti', 'azerty']] },
		behind: ['home_row', 'sfb', 'distance'].map((id) => ({ id, corpus, ids: ranked, of: id })),
		facts: [
			{ id: 'digits', keys: 'base/12345' },
			{ id: 'french', keys: 'base/éèêà' },
			{ id: 'symbols', keys: 'option/()[]{}' },
			{ id: 'keyboards', keys: ['ISO', 'ANSI'] }
		],
		french: { name: 'ranking', args: [corpus, ranked] }
	});
});

test('the app page adds up the abbreviations and reads its threshold', async () => {
	const page = await loadSite(at(`${APP}/`), {
		...head,
		...catalogue,
		'#lib/i18n/index.js': i18nDouble({ 'app.expansion.shown': ['x', 'y'] }),
		[`${up(4)}content/data/catalog/app_figures.json`]: { figures: ['fig'] },
		'#manifest/products.json': { default: { products: { app: { current: { slug: 'sl' } } } } },
		'#site-seo/lib/jsonld.js': { softwareApplication: (seo, node) => ({ seo, node }) },
		'#lib/server/data.server.js': {
			content: {
				counts: { actions: 7, hotstrings: 8, settings: 9, ui_languages: ['en', 'fr'] }
			},
			hotstring: (trigger) => `<${trigger}>`,
			requiredValue: (key) => `value of ${key}`
		},
		'#lib/server/downloads.server.js': { appDownloads: call('systems') }
	});
	assert.deepEqual(page.load({ params: { lang: 'fr' } }), {
		head: {
			...plainHead('fr', `/${APP}`, 'app'),
			jsonld: [
				{
					seo: headDouble.seo,
					node: {
						name: 'fr:products.app',
						description: 'fr:app.description',
						path: `/${APP}`,
						category: 'UtilitiesApplication',
						operatingSystem: 'Windows, macOS, Linux'
					}
				}
			]
		},
		expansions: ['<x>', '<y>'],
		entries: 1007,
		actions: 7,
		threshold: 'value of tap_hold.sl.default_activation_ms',
		counts: { hotstrings: 8, settings: 9, languages: 2 },
		figures: ['fig'],
		systems: { name: 'systems', args: ['fr'] }
	});
});

test('the AI page strips menu marks and drops profiles that count', async () => {
	const profile = (label, labelEn) => ({ label, labelEn });
	const page = await loadSite(at(`${APP}/ai/`), {
		...base,
		'#lib/server/ai-catalogue.server.js': {
			aiData: () => ({
				aiProviders: [{ name: 'n', families: 'f', modelCount: 4, range: 'r', familyCount: 1 }],
				aiTotalModels: 40,
				aiParamRange: { min: '1', max: '2' },
				apiProviders: [{ id: 'i', label: 'L' }],
				aiProfiles: [
					profile('●○○ Simple été', '●○○ Plain one'),
					profile('✎ Deux mots ✎', 'Two words ✎'),
					profile('Compte {n}', 'Count {ab}'),
					profile('Accolades {}', 'Braces {N}')
				],
				llmDefaults: { debounceMs: 1 }
			})
		}
	});
	const data = page.load({ params: { lang: 'fr' } });
	assert.deepEqual(data, {
		head: plainHead('fr', `/${APP}/ai`, 'ai'),
		makers: [{ name: 'n', families: 'f', models: 4, range: 'r' }],
		models: 40,
		range: { min: '1', max: '2' },
		providers: ['L'],
		profiles: ['Simple été', 'Deux mots ✎', 'Accolades {}'],
		defaults: { debounceMs: 1 }
	});
	assert.deepEqual(page.load({ params: {} }).profiles, ['Plain one', 'Two words ✎', 'Braces {N}']);
});

test('the help page asks its questions with the page that answers at length', async () => {
	const page = await loadSite(at(`${APP}/help/`), {
		...base,
		'#site-seo/lib/jsonld.js': { faqPage: (questions) => ({ faq: questions }) }
	});
	const questions = [
		['internet', `/${APP}/ai`, 'ai.name'],
		['difference', '/ergopti', 'nav.layout'],
		['layout'],
		['speed'],
		['apps'],
		['systems', '/download', 'nav.download'],
		['price'],
		['rights', '/download', 'nav.download'],
		['remove', `/${APP}/settings`, 'settings.name']
	].map(([id, route, label]) => ({
		id,
		question: `fr:help.items.${id}.question`,
		answer: `fr:help.items.${id}.answer`,
		more: route ? { route, label: `fr:${label}` } : null
	}));
	assert.deepEqual(page.load({ params: { lang: 'fr' } }), {
		head: {
			...plainHead('fr', `/${APP}/help`, 'help'),
			jsonld: [{ faq: questions.map(({ question, answer }) => ({ question, answer })) }]
		},
		questions
	});
});

test('the settings page counts each area per system', async () => {
	const setting = (windows, macos, linux) => ({
		platforms: {
			windows: { available: windows },
			macos: { available: macos },
			linux: { available: linux }
		}
	});
	const page = await loadSite(at(`${APP}/settings/`), {
		...base,
		'#lib/server/languages.server.js': { appLanguages: () => ['a', 'b', 'c'] },
		'#lib/server/data.server.js': {
			content: {
				counts: { settings: 42 },
				modules: [
					{ path: 'script.a', settings: [setting(true, true, false), setting(true, false, false)] },
					{ path: 'hotstrings', settings: [setting(false, false, true)] },
					{ path: 'llm.x', settings: [setting(true, false, false)] },
					{ path: 'metrics.x', settings: [setting(false, true, false)] },
					{ path: 'shortcuts.x', settings: [setting(true, true, true)] },
					{ path: 'layout.x', settings: [setting(false, false, true)] },
					{ path: 'gestures.x', settings: [setting(false, true, false)] },
					{ path: 'unknown.script', settings: [setting(true, false, true)] },
					{ path: 'script.b', settings: [setting(false, true, false)] }
				]
			}
		}
	});
	const area = (id, windows, macos, linux) => ({ id, windows, macos, linux });
	const expected = [
		area('script', 2, 2, 0),
		area('hotstrings', 0, 0, 1),
		area('llm', 1, 0, 0),
		area('metrics', 0, 1, 0),
		area('shortcuts', 1, 1, 1),
		area('layout', 0, 0, 1),
		area('gestures', 0, 1, 0),
		area('other', 1, 0, 1)
	];
	const data = page.load({ params: { lang: 'fr' } });
	assert.deepEqual(data, {
		head: {
			...plainHead('fr', `/${APP}/settings`, 'settings'),
			description: 'fr:settings.description{"count":"#fr:42","languages":3}'
		},
		count: 42,
		systems: ['windows', 'macos', 'linux'],
		areas: expected,
		languages: ['a', 'b', 'c']
	});
	// A second load counts from zero again.
	assert.deepEqual(page.load({ params: {} }).areas, expected);
});

test('the abbreviations page shows one example per family and the total', async () => {
	const asked = [];
	const page = await loadSite(at(`${APP}/text-expansion/`), {
		...base,
		...catalogue,
		'#lib/server/template-variables.server.js': {
			templateList: (...args) => (asked.push(args), { count: 12 })
		}
	});
	assert.deepEqual(page.load({ params: { lang: 'fr' } }), {
		head: {
			...plainHead('fr', `/${APP}/text-expansion`, 'expansion'),
			description: 'fr:expansion.description{"count":"#fr:1007"}'
		},
		count: 1007,
		families: [
			{ id: 'one', lang: 'fr', count: 3, example: ['a', 'b'] },
			{ id: 'two', lang: null, count: 1004, example: ['g', 'h'] }
		],
		variables: 12
	});
	assert.deepEqual(asked, [[]]);
});

test('a family page names its sections without the examples of the menu', async () => {
	const page = await loadSite(at(`${APP}/text-expansion/[family]/`), {
		...base,
		...catalogue,
		...kit
	});
	const data = page.load({ params: { lang: 'fr', family: 'one' } });
	assert.deepEqual(data, {
		head: {
			language: 'fr',
			path: `/${APP}/text-expansion/one`,
			title: 'fr:expansion.family.title{"name":"fr:expansion.families.one.name"}',
			description:
				'fr:expansion.family.description{"name":"fr:expansion.families.one.name","count":"#fr:3"}'
		},
		id: 'one',
		name: 'fr:expansion.families.one.name',
		lang: 'fr',
		count: 3,
		sections: [
			{ id: 's', label: 'Lieux', entries: families[0].sections[0].entries },
			{ id: 't', label: 'A:b', entries: [['e', 'f']] }
		]
	});
	assert.deepEqual(
		page.load({ params: { family: 'one' } }).sections.map((section) => section.label),
		['Places', 'A: b\nc']
	);
	assert.throws(() => page.load({ params: { family: 'three' } }), { status: 404 });
	assert.deepEqual(page.entries(), [
		{ family: 'one', lang: undefined },
		{ family: 'two', lang: undefined },
		{ family: 'one', lang: 'fr' },
		{ family: 'two', lang: 'fr' }
	]);
});

test('the variables page hands over the list of its language', async () => {
	const page = await loadSite(at(`${APP}/text-expansion/variables/`), {
		...base,
		'#lib/server/template-variables.server.js': {
			templateList: (lang) => ({
				count: 5,
				families: [lang],
				refusals: { r: 1 },
				names: ['n'],
				scripts: ['s'],
				extra: 1
			})
		}
	});
	assert.deepEqual(page.load({ params: { lang: 'fr' } }), {
		head: {
			...plainHead('fr', `/${APP}/text-expansion/variables`, 'variables'),
			description: 'fr:variables.description{"count":5}'
		},
		count: 5,
		families: ['fr'],
		refusals: { r: 1 },
		names: ['n'],
		scripts: ['s']
	});
});
