// tools/test/svelte-site/server/site-routes-developers.test.mjs

/**
 * ==============================================================================
 * MODULE: Route Data of the Developer Pages
 * DESCRIPTION:
 * The list of packages by group, and one package's reference: its description
 * for search engines, its links and its drawing.
 * ==============================================================================
 */

import repoPaths from '../../../lib/repo-paths.cjs';
import path from 'node:path';
import assert from 'node:assert/strict';
import { test } from 'node:test';
import modules from '../../../lib/modules/modules.cjs';
import en from '#lib/i18n/locales/en.json' with { type: 'json' };
import fr from '#lib/i18n/locales/fr.json' with { type: 'json' };
import { headOf, loadRoute, PAGES } from '../support/site-route-doubles.mjs';

const { PACKAGE_GROUPS } = modules;
const REPO = 'https://github.com/adrienm7/ergopti';
/** A source file and a note of a package, named from the package's folder. */
const SOURCE = path.posix.join('src', 'a.js');
const NOTE = `${repoPaths.rel('docs')}/http:x.md`;
const entry = (name, group, extra = {}) => ({
	name,
	package_name: `@x/${name}`,
	group,
	description: 'About it.',
	dir: repoPaths.rel('packages', name),
	api: { items: [{ name: 'f', source: SOURCE }] },
	sections: [{ heading: 'Use', markdown: 'body' }],
	changelog: [{ version: '1', date: 'd', entries: ['line'] }],
	...extra
});

test('the packages are listed by group, with how many names each exports', async () => {
	const packages = [entry('b', 'services'), entry('a', 'layout'), entry('c', 'layout')];
	const { load } = await loadRoute(`${PAGES}/developers/+page.server.js`, {
		'#lib/server/packages.server.js': { packagesIn: () => packages }
	});
	const listed = (name) => ({
		name,
		package_name: `@x/${name}`,
		description: 'About it.',
		items: 1
	});
	assert.deepEqual(load({ params: { lang: 'fr' } }), {
		head: headOf('fr', '/developers', 'developers'),
		count: 3,
		groups: [
			{ id: 'layout', packages: [listed('a'), listed('c')] },
			{ id: 'analysis', packages: [] },
			{ id: 'features', packages: [] },
			{ id: 'core', packages: [] },
			{ id: 'services', packages: [listed('b')] }
		]
	});
	const stray = await loadRoute(`${PAGES}/developers/+page.server.js`, {
		'#lib/server/packages.server.js': { packagesIn: () => [entry('z', 'other')] }
	});
	assert.throws(() => stray.load({ params: {} }), new Error('developers: z is in no listed group'));
});

test('every group a package may live in is listed and has its words', async () => {
	const { load } = await loadRoute(`${PAGES}/developers/+page.server.js`, {
		'#lib/server/packages.server.js': {
			packagesIn: () => PACKAGE_GROUPS.map((group) => entry(group, group))
		}
	});
	const shown = load({ params: { lang: 'en' } }).groups;
	assert.deepEqual(shown.map(({ id }) => id).sort(), [...PACKAGE_GROUPS].sort());
	for (const words of [en, fr])
		for (const { id } of shown)
			assert.deepEqual(Object.keys(words.developers.groups[id]), ['kicker', 'title'], id);
});

/** The page of one package over these. */
const reference = (packages) =>
	loadRoute(`${PAGES}/developers/[package]/+page.server.js`, {
		'#lib/server/data.server.js': { board: (layers) => ['board', layers] },
		'#lib/server/keyboard-words.server.js': { keyboardWords: (lang) => `words ${lang}` },
		'#lib/server/markdown-table.server.js': { tableRenderer: (label) => label },
		'#lib/server/packages.server.js': { packagesIn: () => packages },
		'#lib/server/readme.server.js': {
			renderReadme: (markdown, link, language, table) => ({
				markdown,
				links: [link('http://a.test'), link('https://a.test'), link(NOTE)],
				language,
				table: table?.(2)
			})
		}
	});

test('a package’s page renders its passages, its links opening the repository', async () => {
	const { load, entries } = await reference([entry('a', 'layout')]);
	assert.deepEqual(entries(), [
		{ package: 'a', lang: undefined },
		{ package: 'a', lang: 'fr' }
	]);
	const links = ['http://a.test', 'https://a.test', `${REPO}/blob/dev/packages/a/docs/http:x.md`];
	const page = load({ params: { package: 'a', lang: 'fr' } });
	assert.deepEqual(page, {
		head: {
			language: 'fr',
			path: '/developers/a',
			title: 'fr:developers.package.title{"name":"@x/a"}',
			description: '@x/a. About it. fr:developers.title.'
		},
		name: '@x/a',
		board: null,
		description: 'About it.',
		source: `${REPO}/tree/dev/packages/a`,
		sections: [
			{
				heading: 'Use',
				html: { markdown: 'body', links, language: 'fr', table: 'fr:learn.table{"count":2}' }
			}
		],
		items: [{ name: 'f', source: `${REPO}/blob/dev/src/a.js` }],
		changes: [
			{
				version: '1',
				date: 'd',
				lines: [{ markdown: 'line', links, language: undefined, table: undefined }]
			}
		]
	});
	assert.throws(() => load({ params: { package: 'none' } }), { status: 404 });
});

test('the package that draws keyboards shows one, in the page’s words', async () => {
	const { load } = await reference([entry('keyviz', 'layout')]);
	assert.deepEqual(load({ params: { package: 'keyviz', lang: 'fr' } }).board, {
		svg: ['board', { single: 'base' }],
		words: 'words fr'
	});
});

test('a description has the length a search result shows', async () => {
	const described = async (description) => {
		const { load } = await reference([entry('a', 'layout', { description })]);
		return load({ params: { package: 'a' } }).head.description;
	};
	// « @x/a. » and a space take six characters.
	const short = 'x'.repeat(43);
	assert.equal(await described(short), `@x/a. ${short} undefined:developers.title.`);
	const least = 'x'.repeat(44);
	assert.equal(await described(least), `@x/a. ${least}`);
	const most = `${'x'.repeat(100)} ${'y'.repeat(58)}`;
	assert.equal(await described(most), `@x/a. ${most}`);
	const long = `${'x'.repeat(100)} ${'y'.repeat(57)} z`;
	assert.equal(await described(long), `@x/a. ${'x'.repeat(100)} ${'y'.repeat(57)}…`);
	// A word that would end past the length is left out whole.
	const over = `${'x'.repeat(100)} ${'y'.repeat(58)} z`;
	assert.equal(await described(over), `@x/a. ${'x'.repeat(100)}…`);
	const cut = `${'x'.repeat(100)} ${'y'.repeat(56)} zzzz`;
	assert.equal(await described(cut), `@x/a. ${'x'.repeat(100)} ${'y'.repeat(56)}…`);
});
