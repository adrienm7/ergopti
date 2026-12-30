// tools/test/svelte-site/server/site-routes-home.test.mjs

/**
 * ==============================================================================
 * MODULE: Route Data of the Home, App and Layout Pages
 * DESCRIPTION:
 * What the loads of the pages about our own products make of their readers.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { APP_ROUTE, headOf, importOf, loadRoute, PAGES } from '../support/site-route-doubles.mjs';

const RANKED = ['ergopti', 'optimot', 'ergol', 'bepo', 'colemak_dh', 'dvorak', 'qwerty', 'azerty'];
const FRENCH = 'fr_wikipedia_1m';
const calls =
	(name) =>
	(...args) => [name, ...args];
const content = { counts: { hotstrings: 1, settings: 2, ui_languages: ['a', 'b', 'c'] } };
/** The words of a feature name it, its system and the language they were asked in. */
const features = {
	shownFeatures: (ids, system, lang) =>
		ids.map((id) => ({ id, summary: `${id} on ${system} in ${lang}.` }))
};
/** The features each page shows, in place of the site's own choice. */
const shown = {
	home: { computer: ['a'], phone: ['b'], tools: { lab: ['c', 'e'] } },
	app: ['d']
};
const product = {
	'#manifest/products.json': { default: { products: { app: { current: { slug: 'tool' } } } } }
};
const families = { hotstringFamilies: () => [{ count: 4 }, { count: 6 }] };
const figures = { figures: 'figures' };
const downloads = {
	DOWNLOADS: { windows: { app: 'exe' } },
	appDownloads: (language) => ['systems', language],
	mainDownload: (language) => ['main', language]
};
const jsonld = {
	'#site-seo/lib/jsonld.js': { softwareApplication: (seo, node) => ({ software: node }) }
};
const software = (lang, path, name, description, systems = 'Windows, macOS, Linux') => ({
	software: {
		name: `${lang}:${name}`,
		description: `${lang}:${description}`,
		path,
		category: 'UtilitiesApplication',
		operatingSystem: systems
	}
});

test('the home page shows the app on both kinds of device, our layout and three articles', async () => {
	const { load } = await loadRoute(`${PAGES}/+page.server.js`, {
		...product,
		'../../../content/data/catalog/app_figures.json': figures,
		'../../../content/data/catalog/shown_features.json': shown,
		'#lib/server/features.server.js': features,
		'#lib/server/data.server.js': {
			content,
			hotstring: (trigger) => `typed ${trigger}`,
			layerBoard: calls('layerBoard'),
			layoutVersion: '9',
			ranking: calls('ranking'),
			requiredValue: (key) => `value of ${key}`
		},
		'#lib/server/phone-pictures.server.js': { phonePictures: calls('pictures') },
		'#lib/server/board-layers.server.js': { pressedKeys: calls('pressedKeys') },
		'#lib/server/downloads.server.js': downloads,
		'#lib/server/hotstring-catalogue.server.js': families,
		'#lib/server/learn.server.js': { card: calls('card') },
		'#lib/js/shareImage.js': {
			shareImages: {
				en: { path: '/en.png', alt: 'en alt' },
				fr: { path: '/fr.png', alt: 'fr alt' }
			}
		}
	});
	for (const [lang, written] of [
		['fr', 'fr'],
		[undefined, 'en']
	])
		assert.deepEqual(load({ params: { lang } }), {
			head: {
				...headOf(lang, '/', 'home'),
				image: `/${written}.png`,
				imageAlt: `${written} alt`,
				imageSize: { path: `/${written}.png`, alt: `${written} alt` }
			},
			svg: ['layerBoard', 'base'],
			pressed: ['pressedKeys', lang],
			version: '9',
			main: ['main', lang],
			expansions: [1, 2].map((at) => `typed ${lang}:app.expansion.shown:${at}`),
			computer: [{ id: 'a', summary: `a on windows in ${lang}.` }],
			phone: [{ id: 'b', summary: `b on android in ${lang}.` }],
			pictures: ['pictures', ['common', 'accents', 'drawn']],
			threshold: 'value of tap_hold.tool.default_activation_ms',
			tools: { lab: `c on windows in ${lang}. e on windows in ${lang}.` },
			french: ['ranking', FRENCH, RANKED, lang],
			entries: 10,
			counts: { hotstrings: 1, settings: 2, languages: 3 },
			figures: 'figures',
			articlesLanguage: written,
			articles: [
				'what-are-home-row-mods',
				'what-is-keyboard-layout-optimization',
				'typing-ergonomics-and-rsi'
			].map((slug) => ['card', written, 'articles', slug])
		});
});

test('the app page counts what it does and names each system', async () => {
	const { load } = await loadRoute(`${PAGES}/${APP_ROUTE}/+page.server.js`, {
		...jsonld,
		[importOf(`${PAGES}/${APP_ROUTE}/+page.server.js`, 'content/data/catalog/app_figures.json')]:
			figures,
		[importOf(`${PAGES}/${APP_ROUTE}/+page.server.js`, 'content/data/catalog/shown_features.json')]:
			shown,
		'#lib/server/features.server.js': features,
		...product,
		'#lib/server/data.server.js': {
			content,
			hotstring: (trigger) => `typed ${trigger}`,
			requiredValue: (key) => `value of ${key}`
		},
		'#lib/server/downloads.server.js': downloads,
		'#lib/server/hotstring-catalogue.server.js': families
	});
	assert.deepEqual(load({ params: { lang: 'fr' } }), {
		head: {
			...headOf('fr', `/${APP_ROUTE}`, 'app'),
			jsonld: [
				software(
					'fr',
					`/${APP_ROUTE}`,
					'products.app',
					'app.description',
					'Windows, macOS, Linux, Android'
				)
			]
		},
		expansions: ['typed fr:app.expansion.shown:1', 'typed fr:app.expansion.shown:2'],
		entries: 10,
		features: [{ id: 'd', summary: 'd on windows in fr.' }],
		threshold: 'value of tap_hold.tool.default_activation_ms',
		counts: { hotstrings: 1, settings: 2, languages: 3 },
		figures: 'figures',
		main: ['main', 'fr'],
		systems: ['systems', 'fr']
	});
});

test('the layout page measures our layout beside the usual French one', async () => {
	const typed = [];
	const { load } = await loadRoute(`${PAGES}/ergopti/+page.server.js`, {
		...jsonld,
		'#lib/server/board-layers.server.js': { layeredBoard: calls('boards') },
		'#lib/server/board-use.server.js': { punctuationBoards: () => 'punctuation' },
		'#lib/server/data.server.js': {
			best: (corpus, id, ids) => ({ of: [corpus, ids] }),
			fingerShares: calls('fingers'),
			homeRow: () => 'ours',
			keysTyping: (layer, characters) => (typed.push([layer, characters]), [layer, characters]),
			layoutVersion: '9',
			ranking: calls('ranking'),
			referenceHomeRow: calls('row'),
			versus: (corpus, id, other) => ({ of: [corpus, other] })
		}
	});
	const facts = [
		['digits', ['base', '12345']],
		['french', ['base', 'éèêà']],
		['symbols', ['option', '()[]{}']],
		['rolls', ['base', 'aient']],
		['extended', [',', 'e']],
		['keyboards', ['ISO', 'ANSI']],
		['emulated', ['Ctrl', 'Alt']],
		['borrowed', ['AltGr', '(']]
	];
	assert.deepEqual(load({ params: { lang: 'fr' } }), {
		head: {
			...headOf('fr', '/ergopti', 'layout'),
			jsonld: [software('fr', '/ergopti', 'products.layout', 'layout.description')]
		},
		board: ['boards', 'fr'],
		version: '9',
		measures: ['home_row', 'sfb', 'distance', 'redirect'].map((id) => ({
			id,
			of: [FRENCH, 'azerty']
		})),
		homeRows: { ours: 'ours', theirs: ['row', 'azerty'] },
		fingers: ['fingers', FRENCH, ['ergopti', 'azerty']],
		behind: ['home_row', 'sfb', 'distance'].map((id) => ({ id, of: [FRENCH, RANKED] })),
		facts: facts.map(([id, keys]) => ({ id, keys })),
		punctuation: 'punctuation',
		french: ['ranking', FRENCH, RANKED, 'fr']
	});
});

test('the app’s additions and the playground draw in the page’s language', async () => {
	const plus = await loadRoute(`${PAGES}/ergopti/plus/+page.server.js`, {
		'#lib/server/layout-extras.server.js': { plusGroups: calls('groups') }
	});
	for (const [lang, written] of [
		['fr', 'fr'],
		[undefined, 'en']
	])
		assert.deepEqual(plus.load({ params: { lang } }), {
			head: headOf(lang, '/ergopti/plus', 'plus'),
			groups: ['groups', written]
		});
	const playground = await loadRoute(`${PAGES}/playground/+page.server.js`, {
		'#lib/server/data.server.js': { board: calls('board') }
	});
	const page = playground.load({ params: { lang: 'fr' } });
	assert.deepEqual(page.head, headOf('fr', '/playground', 'playground'));
	assert.deepEqual(page.board, ['board', { single: 'base' }]);
	assert.deepEqual(
		Object.entries(JSON.parse(page.words)),
		[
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
		].map((id) => [id, `fr:playground.live.${id}`])
	);
});
