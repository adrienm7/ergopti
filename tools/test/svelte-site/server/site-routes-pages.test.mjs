// tools/test/svelte-site/server/site-routes-pages.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Page Loads
 * DESCRIPTION:
 * What the reference pages of the site (accessibility, search, changelog,
 * comparisons, developers) hand to their page, the data readers replaced by
 * recording doubles.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { at, head, kit, base, call, plainHead, catalogue } from '../support/site-page-doubles.mjs';
import { loadSite } from '../support/site-routes-loader.mjs';
import repoPaths from '../../../lib/repo-paths.cjs';
import { up } from '../support/site-specifiers.mjs';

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
		[`${up(4)}content/data/_history/site_history.json`]: {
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
		'#lib/server/catalogue.server.js': { catalogueEntries: call('entries') },
		'#lib/server/pairs.server.js': { pairLinks: call('pairs') }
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
	assert.deepEqual(data.pairs, { name: 'pairs', args: ['fr'] });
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

/** A folder of the packages root, as a package records it. */
const DIR = `${repoPaths.rel('packages')}/tool`;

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
		dir: DIR,
		sections: [{ heading: 'Use', markdown: 'guide/a.md' }],
		api: { items: [{ name: 'f', source: `${DIR}/f.js#L1` }] },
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
		source: `${repo}/tree/dev/${DIR}`,
		sections: [
			{
				heading: 'Use',
				html: {
					markdown: 'guide/a.md',
					href: `${repo}/blob/dev/${DIR}/guide/a.md`,
					lang: 'fr'
				}
			}
		],
		items: [{ name: 'f', source: `${repo}/blob/dev/${DIR}/f.js#L1` }],
		changes: [
			{
				version: '1.1',
				date: '2026-01-01',
				lines: ['x', 'y'].map((line) => ({
					markdown: line,
					href: `${repo}/blob/dev/${DIR}/${line}`,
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
			kept ? href : `${repo}/blob/dev/${DIR}/${href}`,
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
