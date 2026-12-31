// tools/test/svelte-site/server/site-server-catalogue.test.mjs

/**
 * ==============================================================================
 * MODULE: Comparison Catalogue Reader Behavior
 * DESCRIPTION:
 * Runs lib/server/catalogue.server.js over a few products written here.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadServerModule } from '../support/mutation-site-server-loader.mjs';

const NBSP = '\u00a0';
const feature = (key, support, source) => ({ key, support, source });

const full = {
	id: 'zed',
	name: 'Zed',
	category: 'typing',
	platforms: ['windows', 'linux'],
	version: 'v2',
	released: '2026-01-01',
	price: 'Free',
	checked: '2026-02-02',
	source: 'https://a.test',
	facts: [{ source: 'http://b.test' }, { source: 'https://a.test' }, { source: 'read http: no' }],
	modules: [
		{
			module: 'one',
			features: [feature('dead-key-x', 'yes', 'https://c.test')],
			they_do_better: ['Faster'],
			we_differ: []
		},
		{
			module: 'two',
			summary: 'Short',
			features: [feature('macros', 'partial', 'notes')],
			they_do_better: ['Smaller'],
			we_differ: ['Open']
		},
		{
			module: 'site',
			summary: 'Never shown',
			features: [feature('site-only', 'yes', 'https://site.test')],
			they_do_better: ['Never'],
			we_differ: ['Never']
		}
	]
};
const bare = (id, name, category, module = {}) => ({
	id,
	name,
	category,
	platforms: [],
	version: 'v1',
	checked: 'day',
	source: 'file',
	modules: [{ module: 'one', features: [], they_do_better: [], we_differ: [], ...module }]
});

const content = {
	comparisons: [
		full,
		bare('abc', 'abc', 'typing'),
		bare('s', 'Summary', 'alone', { summary: 'Short' }),
		bare('b', 'Better', 'alone', { they_do_better: ['Faster'] }),
		bare('d', 'Differ', 'alone', { we_differ: ['Open'] })
	],
	comparison_translations: {
		fr: {
			v2: 'v2 ?',
			v1: 'v1',
			Free: 'Gratuit',
			Short: 'Court',
			Faster: 'Plus rapide',
			Smaller: 'Plus petit',
			Open: 'Ouvert'
		}
	}
};

const catalogue = await loadServerModule('catalogue.server.js', {
	'../i18n/index.js': {
		translator: (language) => ({ t: (key) => `${language}:${key}` })
	},
	'../i18n/languages.js': { DEFAULT_LANGUAGE: 'en' },
	'./data.server.js': { content },
	'./features.server.js': { guideRoute: () => null },
	'./learn.server.js': { card: (...args) => args.join('/') }
});

test('the products of a category, by name, the presentation module left out', () => {
	const entries = catalogue.catalogueEntries(undefined, ['typing'], ['dead_key_x', 'macros']);
	assert.deepEqual(entries, [
		{
			id: 'abc',
			name: 'abc',
			systems: [],
			features: { dead_key_x: null, macros: null },
			version: 'v1',
			released: null,
			price: null,
			read: 'day',
			note: null,
			answers: [],
			sources: []
		},
		{
			id: 'zed',
			name: 'Zed',
			systems: ['en:compare.os.windows', 'en:compare.os.linux'],
			features: { dead_key_x: 'yes', macros: 'partial' },
			version: 'v2',
			released: '2026-01-01',
			price: 'Free',
			read: '2026-02-02',
			note: { summary: 'Short', better: ['Faster', 'Smaller'], differ: ['Open'] },
			answers: [{ id: 'dead_key_x', support: 'yes', source: 'https://c.test' }],
			sources: ['https://a.test', 'http://b.test']
		}
	]);
});

test('the license read answers whether the code is open, and none read leaves it unknown', () => {
	content.comparisons.push(
		{ ...bare('1', 'Open', 'code'), licence: 'open-source' },
		{ ...bare('2', 'Public', 'code'), licence: 'public-domain' },
		{ ...bare('3', 'Closed', 'code'), licence: 'proprietary' },
		bare('4', 'Silent', 'code')
	);
	const entries = catalogue.catalogueEntries('en', ['code'], ['open_source']);
	content.comparisons.splice(-4);
	assert.deepEqual(
		entries.map(({ name, features }) => [name, features.open_source]),
		[
			['Closed', 'no'],
			['Open', 'yes'],
			['Public', 'yes'],
			['Silent', null]
		]
	);
});

test('a summary, a better point or a difference alone makes a note', () => {
	const entries = catalogue.catalogueEntries('en', ['alone']);
	assert.deepEqual(
		entries.map(({ name, note }) => [name, note]),
		[
			['Better', { summary: null, better: ['Faster'], differ: [] }],
			['Differ', { summary: null, better: [], differ: ['Open'] }],
			['Summary', { summary: 'Short', better: [], differ: [] }]
		]
	);
	assert.deepEqual(entries[0].features, {});
});

test('another language translates every sentence', () => {
	const [, zed] = catalogue.catalogueEntries('fr', ['typing']);
	assert.equal(zed.version, `v2${NBSP}?`);
	assert.equal(zed.price, 'Gratuit');
	assert.deepEqual(zed.systems, ['fr:compare.os.windows', 'fr:compare.os.linux']);
	assert.deepEqual(zed.note, {
		summary: 'Court',
		better: ['Plus rapide', 'Plus petit'],
		differ: ['Ouvert']
	});
});

test('a sentence without translation, an empty category or column stop the build', () => {
	content.comparisons.push({ ...bare('n', 'New', 'fresh'), version: 'toString' });
	assert.throws(() => catalogue.catalogueEntries('fr', ['fresh']), {
		message: 'comparisons: no fr for « toString »'
	});
	content.comparisons.pop();
	assert.throws(() => catalogue.catalogueEntries(undefined, ['typing', 'none']), {
		message: 'comparisons: no product in none'
	});
	assert.throws(() => catalogue.catalogueEntries(undefined, ['typing'], ['macros', 'site_only']), {
		message: 'comparisons: no product says anything of site_only'
	});
});

test('several categories are listed together', () => {
	const ids = catalogue.catalogueEntries('en', ['typing', 'alone']).map(({ id }) => id);
	assert.deepEqual(ids, ['abc', 'b', 'd', 's', 'zed']);
});
