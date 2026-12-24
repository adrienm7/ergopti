// tools/test/test-mutation-site-routes-pages.mjs

/**
 * ==============================================================================
 * MODULE: Site Page Loads
 * DESCRIPTION:
 * What every +page.server.js of the site hands to its page, with the data
 * readers replaced by recording doubles.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { headDouble, i18nDouble, kitDouble, loadSite } from './support/site-routes-loader.mjs';

const at = (path) => `routes/(site)/[[lang=language]]/${path}+page.server.js`;
const head = { '#lib/server/head.server.js': headDouble };
const i18n = { '#lib/i18n/index.js': i18nDouble() };
const kit = { '@sveltejs/kit': kitDouble };
const base = { ...head, ...i18n };

/** A call recorder whose answer names the call. */
const call =
	(name) =>
	(...args) => ({ name, args });

/** The head a page without extra fields builds. */
const plainHead = (lang, path, key) => ({
	language: lang,
	path,
	title: `${lang}:${key}.title`,
	description: `${lang}:${key}.description`
});

test('accessibility and search only build their head', async () => {
	for (const [dir, path] of [
		['accessibility/', 'accessibility'],
		['search/', 'search']
	]) {
		const page = await loadSite(at(dir), base);
		for (const lang of [undefined, 'fr'])
			assert.deepEqual(page.load({ params: { lang } }), {
				head: plainHead(lang, `/${path}`, path)
			});
	}
});

test('the changelog lists each release with its day and address', async () => {
	const page = await loadSite(at('changelog/'), {
		...base,
		'../../../../content/data/_history/site_history.json': {
			default: {
				releases: [
					{ version: '2.0', tag: 'v2.0', date: '2026-03-04T10:11:12Z', prereleases: ['a'], x: 1 },
					{ version: '1.0', tag: 'v1.0', date: '2025-01-02T00:00:00Z', prereleases: [] }
				]
			}
		}
	});
	assert.deepEqual(page.load({ params: { lang: 'fr' } }), {
		head: plainHead('fr', '/changelog', 'changelog'),
		releases: [
			{
				version: '2.0',
				anchor: 'v2.0',
				day: '2026-03-04',
				prereleases: ['a'],
				href: 'https://github.com/adrienm7/ergopti/releases/tag/v2.0'
			},
			{
				version: '1.0',
				anchor: 'v1.0',
				day: '2025-01-02',
				prereleases: [],
				href: 'https://github.com/adrienm7/ergopti/releases/tag/v1.0'
			}
		]
	});
});

test('the layout comparison measures both corpora and ranks their rows', async () => {
	const page = await loadSite(at('compare/'), {
		...base,
		'#lib/server/data.server.js': {
			metricTable: (lang, corpus, metrics) => ({
				lang,
				id: corpus,
				metrics,
				rows: [{ id: `${corpus}-a` }, { id: `${corpus}-b` }]
			}),
			ranking: call('ranking')
		},
		'#lib/server/catalogue.server.js': { catalogueEntries: call('entries') }
	});
	const metrics = [
		'sfb',
		'sfs',
		'lsb',
		'scissors',
		'redirect',
		'roll_in',
		'alternation',
		'home_row',
		'pinky_load',
		'distance'
	];
	const data = page.load({ params: { lang: 'fr' } });
	assert.deepEqual(data.head, {
		language: 'fr',
		path: '/compare',
		title: 'fr:compare.layouts.title',
		description: 'fr:compare.layouts.description'
	});
	assert.deepEqual(
		data.tables,
		['fr_wikipedia_1m', 'en_wikipedia_1m'].map((corpus) => ({
			lang: 'fr',
			id: corpus,
			metrics,
			rows: [{ id: `${corpus}-a` }, { id: `${corpus}-b` }],
			ranking: { name: 'ranking', args: [corpus, [`${corpus}-a`, `${corpus}-b`]] }
		}))
	);
	assert.deepEqual(data.entries, { name: 'entries', args: ['fr', ['layout']] });
});

test('the app and trainer comparisons name their categories and features', async () => {
	const mocks = {
		...base,
		'#lib/server/catalogue.server.js': { catalogueEntries: call('entries') }
	};
	const apps = (await loadSite(at('compare/apps/'), mocks)).load({ params: {} });
	const features = [
		'key_remapping',
		'layers',
		'tap_hold',
		'combos_chords',
		'per_application_rules',
		'text_expansion',
		'gui_configuration',
		'keyboard_layout_install',
		'ai_features'
	];
	const categories = [
		'remapper',
		'text-expander',
		'automation',
		'layout-editor',
		'firmware',
		'launcher'
	];
	assert.deepEqual(apps, {
		head: plainHead(undefined, '/compare/apps', 'compare.apps'),
		features,
		entries: { name: 'entries', args: [undefined, categories, features] }
	});
	const trainers = (await loadSite(at('compare/trainers/'), mocks)).load({
		params: { lang: 'fr' }
	});
	const skills = [
		'custom_layouts',
		'french_language',
		'adaptive_lessons',
		'ngram_drills',
		'offline',
		'statistics_history',
		'accounts_required',
		'ads',
		'multiplayer'
	];
	assert.deepEqual(trainers, {
		head: plainHead('fr', '/compare/trainers', 'compare.trainers'),
		features: skills,
		entries: { name: 'entries', args: ['fr', ['typing-trainer'], skills] }
	});
});

/** A package of the content model. */
const pkg = (name, group, extra = {}) => ({
	name,
	group,
	package_name: `@e/${name}`,
	description: `about ${name}`,
	api: { items: [1, 2, 3].slice(0, name.length % 3) },
	secret: true,
	...extra
});

test('the developers page groups the packages in order', async () => {
	const list = [
		pkg('s', 'services'),
		pkg('ab', 'layout'),
		pkg('c', 'analysis'),
		pkg('d', 'layout')
	];
	const asked = [];
	const page = await loadSite(at('developers/'), {
		...base,
		'#lib/server/packages.server.js': { packagesIn: (lang) => (asked.push(lang), list) }
	});
	const short = (name, items) => ({
		name,
		package_name: `@e/${name}`,
		description: `about ${name}`,
		items
	});
	assert.deepEqual(page.load({ params: { lang: 'fr' } }), {
		head: plainHead('fr', '/developers', 'developers'),
		count: 4,
		groups: [
			{ id: 'layout', packages: [short('ab', 2), short('d', 1)] },
			{ id: 'analysis', packages: [short('c', 1)] },
			{ id: 'features', packages: [] },
			{ id: 'services', packages: [short('s', 1)] }
		]
	});
	assert.deepEqual(asked, ['fr']);
	list.push(pkg('odd', 'misc'), pkg('later', 'other'));
	assert.throws(() => page.load({ params: {} }), {
		message: 'developers: odd is in no listed group'
	});
});

test('a package page renders its readme, items and changes, and links into the repository', async () => {
	const entry = pkg('tool', 'layout', {
		dir: 'packages/tool',
		sections: [{ heading: 'Use', markdown: 'docs/a.md' }],
		api: { items: [{ name: 'f', source: 'packages/tool/f.js#L1' }] },
		changelog: [{ version: '1.1', date: '2026-01-01', entries: ['x', 'y'], other: 1 }]
	});
	const page = await loadSite(at('developers/[package]/'), {
		...base,
		...kit,
		'#lib/server/data.server.js': { board: call('board') },
		'#lib/server/packages.server.js': {
			packagesIn: () => [pkg('keyviz', 'layout', { ...entry, name: 'keyviz' }), entry]
		},
		'#lib/server/readme.server.js': {
			renderReadme: (markdown, link, lang) => ({ markdown, href: link(markdown), lang })
		}
	});
	const repo = 'https://github.com/adrienm7/ergopti';
	assert.deepEqual(page.load({ params: { lang: 'fr', package: 'tool' } }), {
		head: {
			language: 'fr',
			path: '/developers/tool',
			title: 'fr:developers.package.title{"name":"@e/tool"}',
			description: '@e/tool. about tool fr:developers.title.'
		},
		name: '@e/tool',
		board: null,
		description: 'about tool',
		source: `${repo}/tree/dev/packages/tool`,
		sections: [
			{
				heading: 'Use',
				html: {
					markdown: 'docs/a.md',
					href: `${repo}/blob/dev/packages/tool/docs/a.md`,
					lang: 'fr'
				}
			}
		],
		items: [{ name: 'f', source: `${repo}/blob/dev/packages/tool/f.js#L1` }],
		changes: [
			{
				version: '1.1',
				date: '2026-01-01',
				lines: ['x', 'y'].map((line) => ({
					markdown: line,
					href: `${repo}/blob/dev/packages/tool/${line}`,
					lang: undefined
				}))
			}
		]
	});
	assert.deepEqual(page.load({ params: { package: 'keyviz' } }).board, {
		name: 'board',
		args: [{ single: 'base' }]
	});
	assert.throws(() => page.load({ params: { package: 'none' } }), { status: 404 });

	for (const [href, kept] of [
		['http://a.test', true],
		['https://a.test', true],
		['guide/https://a', false],
		['httpd/notes.md', false]
	]) {
		entry.sections = [{ heading: 'h', markdown: href }];
		assert.equal(
			page.load({ params: { package: 'tool' } }).sections[0].html.href,
			kept ? href : `${repo}/blob/dev/packages/tool/${href}`,
			href
		);
	}
});

test('a package description is cut at a word, or completed, to a length search results show', async () => {
	const entry = pkg('p', 'layout', { dir: 'd', sections: [], changelog: [] });
	entry.package_name = 'P';
	const page = await loadSite(at('developers/[package]/'), {
		...base,
		...kit,
		'#lib/server/data.server.js': { board: call('board') },
		'#lib/server/packages.server.js': { packagesIn: () => [entry] },
		'#lib/server/readme.server.js': { renderReadme: () => '' }
	});
	/** The description of the head when the text « P. … » is `text`. */
	const summary = (text) => {
		assert.ok(text.startsWith('P. '));
		entry.description = text.slice(3);
		return page.load({ params: { package: 'p' } }).head.description;
	};
	const text = (length) => `P. ${'x'.repeat(length - 3)}`;
	assert.equal(summary(text(49)), `${text(49)} undefined:developers.title.`);
	assert.equal(summary(text(50)), text(50));
	const exact = `P. ${'a'.repeat(100)} ${'b'.repeat(61)}`;
	assert.equal(exact.length, 165);
	assert.equal(summary(exact), exact);
	// A space at index 164 is the last one the cut may use.
	const edge = `P. ${'a'.repeat(161)} bbbb`;
	assert.equal(edge.indexOf(' ', 3), 164);
	assert.equal(summary(edge), `${edge.slice(0, 164)}…`);
	// One at index 165 is too far: the cut goes back to the word before.
	const beyond = `P. ${'a'.repeat(100)} ${'b'.repeat(61)} c`;
	assert.equal(beyond.lastIndexOf(' '), 165);
	assert.equal(summary(beyond), `P. ${'a'.repeat(100)}…`);
});

test('every package has a page in every language', async () => {
	const page = await loadSite(at('developers/[package]/'), {
		...head,
		'#lib/server/data.server.js': { board: call('board') },
		'#lib/server/readme.server.js': { renderReadme: () => '' },
		'#lib/server/packages.server.js': {
			packagesIn: (language) => [{ name: `one-${language}` }, { name: 'two' }]
		}
	});
	assert.deepEqual(page.entries(), [
		{ package: 'one-en', lang: undefined },
		{ package: 'two', lang: undefined },
		{ package: 'one-fr', lang: 'fr' },
		{ package: 'two', lang: 'fr' }
	]);
});

/** The downloads module's exports, as doubles. */
const downloads = {
	DOWNLOADS: {
		windows: { app: 'w.exe', appFiles: ['w.exe'], layout: 'wl' },
		macos: { app: 'm', appFiles: ['.zip'], layout: 'ml' },
		linux: { app: 'l', appFiles: ['l.AppImage', 'no'], layout: 'll' }
	},
	INSTALL_COMMAND: 'install-me',
	OS_COMMAND: 'which-os',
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
		systems: [
			{ id: 'linux', lang, layout: 'll' },
			{ id: 'windows', lang, layout: 'wl' }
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
		command: 'install-me',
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

const families = [
	{
		id: 'one',
		lang: 'fr',
		count: 3,
		category: 'c',
		sections: [
			{
				id: 's',
				label: 'Lieux: idf = x',
				labelEn: 'Places: idf★ = y',
				entries: [
					['a', 'b'],
					['c', 'd']
				]
			},
			{ id: 't', label: 'A:b', labelEn: 'A: b\nc', entries: [['e', 'f']] }
		]
	},
	{ id: 'two', lang: null, count: 1004, sections: [{ entries: [['g', 'h']] }] }
];
const catalogue = {
	'#lib/server/hotstring-catalogue.server.js': { hotstringFamilies: () => families }
};

test('the app page adds up the abbreviations and reads its threshold', async () => {
	const page = await loadSite(at('ergoptia/'), {
		...head,
		...catalogue,
		'#lib/i18n/index.js': i18nDouble({ 'app.expansion.shown': ['x', 'y'] }),
		'../../../../content/data/catalog/app_figures.json': { figures: ['fig'] },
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
			...plainHead('fr', '/ergoptia', 'app'),
			jsonld: [
				{
					seo: headDouble.seo,
					node: {
						name: 'fr:products.app',
						description: 'fr:app.description',
						path: '/ergoptia',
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
	const page = await loadSite(at('ergoptia/ai/'), {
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
		head: plainHead('fr', '/ergoptia/ai', 'ai'),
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
	const page = await loadSite(at('ergoptia/help/'), {
		...base,
		'#site-seo/lib/jsonld.js': { faqPage: (questions) => ({ faq: questions }) }
	});
	const questions = [
		['internet', '/ergoptia/ai', 'ai.name'],
		['difference', '/ergopti', 'nav.layout'],
		['layout'],
		['speed'],
		['apps'],
		['systems', '/download', 'nav.download'],
		['price'],
		['rights', '/download', 'nav.download'],
		['remove', '/ergoptia/settings', 'settings.name']
	].map(([id, route, label]) => ({
		id,
		question: `fr:help.items.${id}.question`,
		answer: `fr:help.items.${id}.answer`,
		more: route ? { route, label: `fr:${label}` } : null
	}));
	assert.deepEqual(page.load({ params: { lang: 'fr' } }), {
		head: {
			...plainHead('fr', '/ergoptia/help', 'help'),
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
	const page = await loadSite(at('ergoptia/settings/'), {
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
			...plainHead('fr', '/ergoptia/settings', 'settings'),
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
	const page = await loadSite(at('ergoptia/text-expansion/'), {
		...base,
		...catalogue,
		'#lib/server/template-variables.server.js': {
			templateList: (...args) => (asked.push(args), { count: 12 })
		}
	});
	assert.deepEqual(page.load({ params: { lang: 'fr' } }), {
		head: {
			...plainHead('fr', '/ergoptia/text-expansion', 'expansion'),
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
	const page = await loadSite(at('ergoptia/text-expansion/[family]/'), {
		...base,
		...catalogue,
		...kit
	});
	const data = page.load({ params: { lang: 'fr', family: 'one' } });
	assert.deepEqual(data, {
		head: {
			language: 'fr',
			path: '/ergoptia/text-expansion/one',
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
	const page = await loadSite(at('ergoptia/text-expansion/variables/'), {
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
			...plainHead('fr', '/ergoptia/text-expansion/variables', 'variables'),
			description: 'fr:variables.description{"count":5}'
		},
		count: 5,
		families: ['fr'],
		refusals: { r: 1 },
		names: ['n'],
		scripts: ['s']
	});
});

/** The learn reader as doubles; `terms` are the glossary's cards by slug. */
function learnDouble(terms) {
	return {
		slugs: (language, folder) =>
			folder === 'glossary' ? Object.keys(terms) : [`${language}-a1`, `${language}-a2`],
		card: (language, folder, slug) => terms[slug] ?? `${language}/${folder}/${slug}`,
		posts: (language) => Array.from({ length: 8 }, (_, i) => `${language}-post${i}`),
		glossarySet: (language) => ({ name: `${language} name`, description: `${language} words` })
	};
}

test('the learn pages use the language of their address, English without one', async () => {
	const mocks = { ...base, '#lib/server/learn.server.js': learnDouble({ x: {}, y: {}, z: {} }) };
	const front = await loadSite(at('learn/'), mocks);
	const blog = await loadSite(at('learn/blog/'), mocks);
	for (const [lang, language] of [
		[undefined, 'en'],
		['fr', 'fr']
	]) {
		assert.deepEqual(front.load({ params: { lang } }), {
			head: plainHead(language, '/learn', 'learn'),
			articles: [`${language}/articles/${language}-a1`, `${language}/articles/${language}-a2`],
			posts: [0, 1, 2, 3, 4, 5].map((i) => `${language}-post${i}`),
			terms: 3
		});
		assert.deepEqual(blog.load({ params: { lang } }), {
			head: {
				language,
				path: '/learn/blog',
				title: `${language}:learn.blog_title`,
				description: `${language}:learn.blog_description`
			},
			posts: Array.from({ length: 8 }, (_, i) => `${language}-post${i}`)
		});
	}
});

test('the glossary groups its terms by category, sorted by name', async () => {
	const term = (title, category) => ({ title, category });
	const terms = {
		a: term('Zulu', 'layouts'),
		b: term('alpha', 'layouts'),
		c: term('Metric', 'metrics'),
		d: term('T', 'typing'),
		e: term('E', 'ergonomics'),
		f: term('X', 'text-expansion'),
		g: term('I', 'input'),
		h: term('H', 'hardware'),
		i: term('O', 'operating-systems')
	};
	const page = await loadSite(at('learn/glossary/'), {
		...head,
		'#lib/server/learn.server.js': learnDouble(terms),
		'#lib/server/reading.server.js': {
			glossaryJsonld: (language, list) => ({ language, titles: list.map((one) => one.title) })
		}
	});
	const sorted = ['alpha', 'E', 'H', 'I', 'Metric', 'O', 'T', 'X', 'Zulu'];
	for (const [lang, language] of [
		[undefined, 'en'],
		['fr', 'fr']
	])
		assert.deepEqual(page.load({ params: { lang } }), {
			head: {
				language,
				path: '/learn/glossary',
				title: `${language} name`,
				description: `${language} words`,
				jsonld: [{ language, titles: sorted }]
			},
			groups: [
				['layouts', [terms.b, terms.a]],
				['metrics', [terms.c]],
				['typing', [terms.d]],
				['ergonomics', [terms.e]],
				['text-expansion', [terms.f]],
				['input', [terms.g]],
				['hardware', [terms.h]],
				['operating-systems', [terms.i]]
			].map(([id, list]) => ({ id, terms: list }))
		});
	terms.j = term('Lost', 'nowhere');
	assert.throws(() => page.load({ params: {} }), {
		message: 'glossary: Lost is in no listed category'
	});
});

test('each reading route reads its own content folder', async () => {
	for (const [dir, folder] of [
		['learn/[slug]/', 'articles'],
		['learn/blog/[slug]/', 'posts'],
		['learn/glossary/[slug]/', 'glossary']
	]) {
		const page = await loadSite(at(dir), {
			'#lib/server/reading.server.js': {
				readingEntries: call('entries'),
				readingPage: call('page')
			}
		});
		assert.deepEqual(page.entries(), { name: 'entries', args: [folder] });
		assert.deepEqual(page.load({ params: { lang: 'fr', slug: 'sl' } }), {
			name: 'page',
			args: ['fr', folder, 'sl']
		});
	}
});

/** The legal route with the publisher's approval given or not. */
function legalRoute(published) {
	return loadSite(at('legal/[page]/'), {
		...head,
		...kit,
		'#lib/navigation.js': { LEGAL_PUBLISHED: published },
		'#lib/server/legal.server.js': {
			LEGAL_PAGES: ['notice', 'privacy'],
			legalPage: (language, name) => ({ title: `${language} ${name}`, description: 'd', html: 'h' })
		}
	});
}

test('legal pages exist only once approved, and carry the site name', async () => {
	assert.deepEqual((await legalRoute(false)).entries(), []);
	const page = await legalRoute(true);
	assert.deepEqual(page.entries(), [
		{ page: 'notice', lang: undefined },
		{ page: 'privacy', lang: undefined },
		{ page: 'notice', lang: 'fr' },
		{ page: 'privacy', lang: 'fr' }
	]);
	headDouble.seo.site_name = 'Site';
	for (const [lang, language] of [
		[undefined, 'en'],
		['fr', 'fr']
	])
		assert.deepEqual(page.load({ params: { lang, page: 'privacy' } }), {
			title: `${language} privacy`,
			description: 'd',
			html: 'h',
			head: {
				language: lang,
				path: '/legal/privacy',
				title: `${language} privacy — Site`,
				description: 'd'
			}
		});
	delete headDouble.seo.site_name;
	assert.throws(() => page.load({ params: { page: 'other' } }), { status: 404 });
});

test('the playground draws the layout and hands its words to the script', async () => {
	const page = await loadSite(at('playground/'), {
		...base,
		'#lib/server/data.server.js': { board: call('board') }
	});
	const words = [
		'options',
		'layout',
		'hotstrings',
		'taphold',
		'repeat',
		'field',
		'leave',
		'keys',
		'written',
		'clear',
		'shortcut',
		'action',
		'layer',
		'capsword',
		'loading',
		'failed'
	];
	assert.deepEqual(page.load({ params: { lang: 'fr' } }), {
		head: plainHead('fr', '/playground', 'playground'),
		board: { name: 'board', args: [{ single: 'base' }] },
		words: JSON.stringify(Object.fromEntries(words.map((id) => [id, `fr:playground.live.${id}`])))
	});
});

test('the home page reads its figures and the articles of its language', async () => {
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
	const page = await loadSite(at(''), {
		...head,
		...catalogue,
		'#lib/i18n/index.js': i18nDouble({ 'app.expansion.shown': ['first', 'second'] }),
		'../../../content/data/catalog/app_figures.json': { figures: ['fig'] },
		'#lib/server/data.server.js': {
			betterOn: call('better'),
			board: call('board'),
			content: { counts: { hotstrings: 8, settings: 9, ui_languages: ['en', 'fr', 'de'] } },
			homeRow: call('home'),
			hotstring: (trigger) => `<${trigger}>`,
			layoutVersion: '9.9',
			ranking: call('ranking')
		},
		'#lib/server/downloads.server.js': { DOWNLOADS: { windows: { app: 'w.exe' } } },
		'#lib/server/learn.server.js': { card: (...args) => args.join('/') },
		'#lib/js/shareImage.js': { shareImage: { path: '/i.png', alt: 'alt', width: 2 } }
	});
	for (const [lang, language] of [
		[undefined, 'en'],
		['fr', 'fr']
	])
		assert.deepEqual(page.load({ params: { lang } }), {
			head: {
				language: lang,
				path: '/',
				title: `${lang}:home.title`,
				description: `${lang}:home.description`,
				image: '/i.png',
				imageAlt: 'alt',
				imageSize: { path: '/i.png', alt: 'alt', width: 2 }
			},
			svg: { name: 'board', args: [{ single: 'base' }] },
			version: '9.9',
			windows: 'w.exe',
			homeRow: { name: 'home', args: [] },
			expansion: '<first>',
			french: { name: 'ranking', args: ['fr_wikipedia_1m', ranked] },
			sfb: { name: 'better', args: ['fr_wikipedia_1m', 'sfb', ranked] },
			entries: 1007,
			counts: { hotstrings: 8, settings: 9, languages: 3 },
			figures: ['fig'],
			articlesLanguage: language,
			articles: [
				'what-are-home-row-mods',
				'what-is-keyboard-layout-optimisation',
				'typing-ergonomics-and-rsi'
			].map((slug) => `${language}/articles/${slug}`)
		});
});
