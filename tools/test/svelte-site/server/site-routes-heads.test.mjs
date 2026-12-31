// tools/test/svelte-site/server/site-routes-heads.test.mjs

/**
 * ==============================================================================
 * MODULE: Route Heads and One-Reader Pages
 * DESCRIPTION:
 * The pages that only name their address and words, those that add one list, and
 * the redirect pages that boot no app.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { resolve } from 'node:path';
import products from '@ergopti/manifest/products.json' with { type: 'json' };
import { test } from 'node:test';
import { APP_ROUTE, headOf, loadRoute, PAGES } from '../support/site-route-doubles.mjs';
import { loadSite, ROOT, WEB } from '../support/site-routes-loader.mjs';

const PLAIN = [
	['accessibility', '/accessibility', 'accessibility'],
	[`${APP_ROUTE}/statistics`, `/${APP_ROUTE}/statistics`, 'statistics'],
	['search', '/search', 'search']
];

test('a page of words names its address and its words', async () => {
	for (const [folder, path, section] of PLAIN) {
		const { load } = await loadRoute(`${PAGES}/${folder}/+page.server.js`);
		for (const lang of ['fr', undefined])
			assert.deepEqual(load({ params: { lang } }), { head: headOf(lang, path, section) }, folder);
	}
});

test('each Lab page is that of its own tool', async () => {
	for (const [folder, tool] of [
		['lab', 'lab'],
		['lab/comparer', 'labCompare'],
		['lab/optimiser', 'labOptimize'],
		['lab/essayer', 'labTry'],
		['lab/ergotype', 'trainer']
	]) {
		const { load } = await loadRoute(`${PAGES}/${folder}/+page.server.js`, {
			'#lib/server/lab.server.js': { labPage: (name) => `page of ${name}` }
		});
		assert.equal(load, `page of ${tool}`, folder);
	}
	const { load } = await loadRoute(`${PAGES}/lab/+layout.server.js`);
	assert.deepEqual(load(), { workspace: true });
});

test('the comparisons of products list them by category and feature', async () => {
	for (const [folder, path, section, categories, features, module] of [
		[
			'apps',
			'/compare/apps',
			'compare.apps',
			['remapper', 'text-expander', 'automation', 'layout-editor', 'firmware', 'launcher'],
			[
				'key_remapping',
				'layers',
				'tap_hold',
				'combos_chords',
				'per_application_rules',
				'text_expansion',
				'autocorrection',
				'gui_configuration',
				'keyboard_layout_install',
				'typing_statistics',
				'clipboard_history',
				'touchpad_gestures',
				'ai_features',
				'open_source'
			],
			products.products.app.current.folder
		],
		[
			'trainers',
			'/compare/trainers',
			'compare.trainers',
			['typing-trainer'],
			[
				'custom_layouts',
				'french_language',
				'adaptive_lessons',
				'ngram_drills',
				'offline',
				'statistics_history',
				'accounts_required',
				'ads',
				'multiplayer',
				'open_source'
			],
			'ergotype'
		]
	]) {
		const { load } = await loadRoute(`${PAGES}/compare/${folder}/+page.server.js`, {
			'#lib/server/catalogue.server.js': {
				catalogueEntries: (...args) => args,
				ourEntry: (...args) => args
			}
		});
		assert.deepEqual(load({ params: { lang: 'fr' } }), {
			head: headOf('fr', path, section),
			features,
			ours: ['fr', module, features],
			entries: ['fr', categories, features]
		});
	}
});

test('the phone keyboards are compared part by part, in one order for every table', async () => {
	const { load } = await loadRoute(`${PAGES}/compare/phone-keyboards/+page.server.js`, {
		'#lib/server/catalogue.server.js': {
			catalogueEntries: (...args) => args,
			ourEntry: (...args) => args
		}
	});
	const { head, parts, ours, entries } = load({ params: { lang: 'fr' } });
	assert.deepEqual(head, headOf('fr', '/compare/phone-keyboards', 'compare.phones'));
	assert.deepEqual(
		parts.map(({ features }) => features[0]),
		['autocorrection', 'custom_layouts', 'clipboard_history']
	);
	const all = parts.flatMap(({ features }) => features);
	assert.equal(new Set(all).size, all.length, 'no column twice');
	assert.deepEqual(ours, ['fr', 'touch-keyboard', all]);
	assert.deepEqual(entries, ['fr', ['phone-keyboard'], all]);
});

test('a guide has a title and a description of the length search results show', async () => {
	const guides = {
		short: { name: 'Dictation', summary: 'Writes what is said.' },
		long: { name: 'N'.repeat(40), summary: 'S'.repeat(60) }
	};
	const { load } = await loadRoute(
		`${PAGES}/${APP_ROUTE}/features/[feature=feature]/+page.server.js`,
		{
			'#lib/server/features.server.js': {
				featureGuide: (id) => guides[id],
				guidedFeatures: () => Object.keys(guides)
			},
			'#lib/server/head.server.js': {
				pageHead: (page) => page,
				seo: { gate: { title_max: 60, description_min: 50 } }
			},
			'#lib/server/phone-pictures.server.js': { phonePictures: () => ({}) },
			'#site-seo/lib/jsonld.js': { breadcrumbList: () => null }
		}
	);
	const headed = (feature) => load({ params: { feature, lang: 'fr' } }).head;
	const short = headed('short');
	assert.equal(short.title, 'fr:features.guide.title{"name":"Dictation"}');
	assert.equal(short.description, 'Writes what is said. fr:features.guide.description');
	assert.equal(headed('long').title, guides.long.name, 'the name alone');
	assert.equal(headed('long').description, guides.long.summary, 'long enough as it is');
	assert.throws(() => headed('gone'));
});

/** A page that compares the tools of one family. */
const FAMILIES = [
	{
		folder: 'editors',
		module: 'editor',
		path: '/compare/editors',
		section: 'compare.editors',
		features: [
			'windows_layout',
			'macos_layout',
			'linux_layout',
			'phone_layout',
			'dead_keys',
			'gui_configuration'
		],
		more: [
			['/lab', 'compare.editors.ours'],
			['/compare/analyzers', 'compare.editors.next']
		]
	},
	{
		folder: 'optimizers',
		module: 'optimizer',
		path: '/compare/optimizers',
		section: 'compare.optimizers',
		features: [
			'in_browser',
			'desktop_app',
			'french_text',
			'layers',
			'pinned_keys',
			'tunable_weights'
		],
		more: [['/compare/analyzers', 'compare.optimizers.next']]
	},
	{
		folder: 'text-expanders',
		module: 'hotstrings',
		path: '/compare/text-expanders',
		section: 'compare.expanders',
		features: [
			'palette',
			'dynamic_variables',
			'fill_in_forms',
			'scripts',
			'case_propagation',
			'per_application_rules',
			'sync'
		],
		more: [
			[`/${APP_ROUTE}/text-expansion`, 'compare.expanders.ours'],
			['/compare/apps', 'compare.expanders.next']
		]
	},
	{
		folder: 'remappers',
		module: 'app-folder',
		path: '/compare/remappers',
		section: 'compare.remappers',
		features: [
			'key_remapping',
			'tap_hold',
			'home_row_mods',
			'layers',
			'combos_chords',
			'per_application_rules',
			'gui_configuration'
		],
		more: [
			[`/${APP_ROUTE}`, 'compare.remappers.ours'],
			['/compare/apps', 'compare.remappers.next']
		]
	}
];

test('the comparisons of a family list its tools and where to read on', async () => {
	for (const { folder, module, path, section, features, more } of FAMILIES) {
		const { load } = await loadRoute(`${PAGES}/compare/${folder}/+page.server.js`, {
			'#manifest/products.json': {
				default: { products: { app: { current: { folder: 'app-folder' } } } }
			},
			'#lib/server/catalogue.server.js': { familyTools: (...args) => args }
		});
		assert.deepEqual(
			load({ params: { lang: 'fr' } }),
			{
				head: headOf('fr', path, section),
				features,
				tools: ['fr', module, features],
				more: more.map(([href, key]) => ({ href, words: `fr:${key}` }))
			},
			folder
		);
	}
});

test('the analyzers page offers our layout in the files of their family', async () => {
	const { load } = await loadRoute(`${PAGES}/compare/analyzers/+page.server.js`, {
		'#lib/js/getVersions.js': { getLatestVersion: (name) => `V(${name})` },
		'#lib/server/catalogue.server.js': { familyTools: (...args) => args }
	});
	const page = load({ params: {} });
	const features = [
		'in_browser',
		'own_text',
		'french_text',
		'dead_keys',
		'modifier_cost',
		'layout_editing',
		'tunable_weights',
		'single_score',
		'share_link'
	];
	assert.deepEqual(page, {
		head: headOf(undefined, '/compare/analyzers', 'compare.analyzers'),
		features,
		files: [
			{ id: 'iso', path: 'layouts/kla_iso/ergopti.vV(kla_iso).fr.iso.json' },
			{ id: 'iso_plus', path: 'layouts/kla_iso/ergopti.vV(kla_iso_plus).fr.iso+.json' },
			{ id: 'ergodox', path: 'layouts/kla_ergodox/ergopti.vV(kla_ergodox).fr.ergodox.json' }
		],
		tools: [undefined, 'analyzer', features],
		more: [
			{ href: '/compare/optimizers', words: 'undefined:compare.analyzers.next' },
			{
				href: '/learn/how-ergopti-scores-a-layout',
				words: 'undefined:compare.layouts.how'
			}
		]
	});
});

/** Every file of the routes with this name. */
const routeFiles = (name) =>
	fs
		.globSync(`**/${name}`, { cwd: resolve(ROOT, WEB, 'routes') })
		.map((file) => `routes/${file.replaceAll('\\', '/')}`);

test('a former address forwards without booting an app, written as a folder', async () => {
	const files = routeFiles('+page.js');
	assert.ok(files.length >= 30, `${files.length} redirect pages`);
	for (const file of files) {
		const page = await loadSite(file);
		// Only a page that stands for several addresses lists them.
		const { entries, ...forward } = page;
		assert.equal(entries !== undefined, file.includes('['), file);
		assert.deepEqual(forward, { csr: false, trailingSlash: 'always' }, file);
	}
});

test('the former blog keeps its list and its 34 texts, in every language', async () => {
	const [file] = routeFiles('+page.js').filter((name) => name.includes('/learn/blog/'));
	const entries = (await loadSite(file)).entries();
	const paths = entries.map(({ lang, slug }) => `${lang ?? ''}/${slug ?? ''}`);
	assert.equal(new Set(paths).size, 2 * (34 + 1));
	for (const known of ['/', 'fr/', '/rolls-or-alternation', 'fr/how-we-measure-sfb'])
		assert.ok(paths.includes(known), known);
});

test('every page is prerendered, and those of the site boot no app', async () => {
	assert.deepEqual({ ...(await loadSite('routes/+layout.js')) }, { prerender: true });
	assert.deepEqual({ ...(await loadSite('routes/(site)/+layout.js')) }, { csr: false });
});

test('an address tells a language, a system and a feature apart', async () => {
	const { params } = await loadSite('params.js', {
		'@sveltejs/kit/params': { defineParams: (matchers) => matchers }
	});
	assert.equal(params.language('fr'), 'fr');
	for (const value of ['en', 'de', '', 'toString']) assert.equal(params.language(value), undefined);
	// Beside the page of a system, the address of a feature: never one for the other.
	assert.equal(params.feature('keep-awake'), 'keep-awake');
	for (const system of ['windows', 'macos', 'linux', 'android', 'ios'])
		assert.equal(params.feature(system), undefined);
});
