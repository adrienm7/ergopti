// tools/test/svelte-site/server/site-routes-learning.test.mjs

/**
 * ==============================================================================
 * MODULE: Route Data of the Learning, Comparison and Developer Pages
 * DESCRIPTION:
 * What the loads of these sections make of their readers, which addresses they
 * prerender and which they refuse.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { headOf, loadRoute, PAGES } from '../support/site-route-doubles.mjs';

const calls =
	(name) =>
	(...args) => [name, ...args];
const reading = {
	'#lib/server/reading.server.js': {
		readingEntries: (folder) => [folder],
		readingPage: calls('page')
	}
};

test('each reading address lists and loads its own folder', async () => {
	for (const [folder, content] of [
		['[slug]', 'articles'],
		['blog/[slug]', 'posts'],
		['glossary/[slug]', 'glossary']
	]) {
		const { load, entries } = await loadRoute(`${PAGES}/learn/${folder}/+page.server.js`, reading);
		assert.deepEqual(entries(), [content], folder);
		assert.deepEqual(load({ params: { lang: 'fr', slug: 's' } }), ['page', 'fr', content, 's']);
	}
});

test('a layout’s page adds its measures to the contents only when it has some', async () => {
	const measures = (language) => ({
		id: 'measures',
		text: `${language}:learn.layouts.measures.title`
	});
	for (const [lang, tables, contents] of [
		['fr', [], ['a']],
		['fr', ['t'], ['a', measures('fr')]],
		[undefined, ['t'], ['a', measures('en')]]
	]) {
		const { load, entries } = await loadRoute(`${PAGES}/learn/layouts/[slug]/+page.server.js`, {
			'#lib/server/reading.server.js': {
				readingEntries: (folder) => [folder],
				readingPage: (lang, folder, slug) => ({
					page: { contents: ['a'], lang, folder, slug },
					head: 'head'
				})
			},
			'#lib/server/layouts.server.js': {
				layoutBoard: (page) => `board of ${page.slug}`,
				layoutMeasures: () => tables
			}
		});
		assert.deepEqual(entries(), ['layouts']);
		assert.deepEqual(load({ params: { lang, slug: 's' } }), {
			page: { contents, lang, folder: 'layouts', slug: 's' },
			head: 'head',
			tables,
			board: 'board of s'
		});
	}
});

/** Cards of a title, a language it was made for and a category. */
const CARDS = {
	a: { title: 'Éa', madeFor: ['en'], category: 'input' },
	b: { title: 'Ez', madeFor: ['fr', 'en'], category: 'layouts' },
	c: { title: 'Dd', madeFor: ['fr'], category: 'input' }
};
const learn = (cards = CARDS) => ({
	'#lib/server/learn.server.js': {
		card: (language, folder, slug) => ({ ...cards[slug], at: `${language}/${folder}/${slug}` }),
		posts: (language) => [1, 2, 3, 4, 5, 6, 7].map((n) => `${language} post ${n}`),
		slugs: (language, folder) => (folder === 'glossary' ? Object.keys(cards) : ['a', 'b']),
		glossarySet: (language) => ({ name: `${language} name`, description: 'words' })
	},
	'#lib/server/reading.server.js': {
		glossaryJsonld: (language, terms) => [language, terms.length]
	}
});

test('the front of Learn counts its parts and shows six posts', async () => {
	const { load } = await loadRoute(`${PAGES}/learn/+page.server.js`, learn());
	for (const [lang, written] of [
		['fr', 'fr'],
		[undefined, 'en']
	]) {
		const page = load({ params: { lang } });
		assert.deepEqual(page.head, headOf(written, '/learn', 'learn'));
		assert.deepEqual(
			page.articles.map(({ at }) => at),
			[`${written}/articles/a`, `${written}/articles/b`]
		);
		assert.deepEqual(
			page.posts,
			[1, 2, 3, 4, 5, 6].map((n) => `${written} post ${n}`)
		);
		assert.equal(page.layouts, 2);
		assert.equal(page.terms, 3);
	}
});

test('the blog lists every post', async () => {
	const { load } = await loadRoute(`${PAGES}/learn/blog/+page.server.js`, learn());
	const page = load({ params: {} });
	assert.deepEqual(page.head, {
		language: 'en',
		path: '/learn/blog',
		title: 'en:learn.blog_title',
		description: 'en:learn.blog_description'
	});
	assert.equal(page.posts.length, 7);
	assert.equal(load({ params: { lang: 'fr' } }).posts[0], 'fr post 1');
});

test('the glossary groups its terms by category, by name', async () => {
	const { load } = await loadRoute(`${PAGES}/learn/glossary/+page.server.js`, learn());
	const page = load({ params: { lang: 'fr' } });
	assert.deepEqual(page.head, {
		language: 'fr',
		path: '/learn/glossary',
		title: 'fr name',
		description: 'words',
		jsonld: [['fr', 3]]
	});
	assert.deepEqual(
		page.groups.map(({ id, terms }) => [id, terms.map(({ title }) => title)]),
		[
			['layouts', ['Ez']],
			['metrics', []],
			['typing', []],
			['ergonomics', []],
			['text-expansion', []],
			['input', ['Dd', 'Éa']],
			['hardware', []],
			['operating-systems', []]
		]
	);
	assert.equal(load({ params: {} }).head.language, 'en');
	const lost = await loadRoute(
		`${PAGES}/learn/glossary/+page.server.js`,
		learn({ x: { title: 'Lost', category: 'none' } })
	);
	assert.throws(
		() => lost.load({ params: {} }),
		new Error('glossary: Lost is in no listed category')
	);
});

test('the layouts are listed by name, those made for French first', async () => {
	const { load } = await loadRoute(`${PAGES}/learn/layouts/+page.server.js`, {
		'#lib/server/learn.server.js': {
			card: (language, folder, slug) => CARDS[slug],
			slugs: () => ['b', 'a', 'c']
		}
	});
	const page = load({ params: { lang: 'fr' } });
	assert.deepEqual(page.head, headOf('fr', '/learn/layouts', 'learn.layouts'));
	assert.deepEqual(page.groups, [
		{ id: 'french', layouts: [CARDS.c, CARDS.b] },
		{ id: 'english', layouts: [CARDS.a] }
	]);
	assert.equal(load({ params: {} }).head.language, 'en');
});

test('the layouts comparison ranks the layouts of each table', async () => {
	const { load } = await loadRoute(`${PAGES}/compare/+page.server.js`, {
		'#lib/server/catalogue.server.js': { catalogueEntries: calls('entries') },
		'#lib/server/data.server.js': {
			metricTable: (lang, corpus, metrics) => ({ corpus, metrics, rows: [{ id: 'x' }] }),
			ranking: calls('ranking')
		},
		'#lib/server/pairs.server.js': { pairLinks: calls('pairs') }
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
	assert.deepEqual(load({ params: { lang: 'fr' } }), {
		head: headOf('fr', '/compare', 'compare.layouts'),
		tables: ['fr_wikipedia_1m', 'en_wikipedia_1m'].map((corpus) => ({
			corpus,
			metrics,
			rows: [{ id: 'x' }],
			ranking: ['ranking', corpus, ['x'], 'fr']
		})),
		pairs: ['pairs', 'fr'],
		entries: ['entries', 'fr', ['layout']]
	});
});

test('a pair has its page in every language, described for search engines', async () => {
	const words = {
		title: 'T',
		description: 'D',
		heading: 'H',
		questions: { items: ['q'] }
	};
	const { load, entries } = await loadRoute(`${PAGES}/compare/[pair]/+page.server.js`, {
		'#site-seo/lib/jsonld.js': {
			breadcrumbList: (seo, trail) => ({ trail }),
			faqPage: (items) => ({ items })
		},
		'#lib/server/pairs.server.js': {
			pairAddresses: () => ['a-vs-b'],
			pairPage: (lang, pair) =>
				pair === 'a-vs-b' ? { path: `/compare/${pair}`, reviewed: 'day', words } : null
		}
	});
	assert.deepEqual(entries(), [{ pair: 'a-vs-b' }, { lang: 'fr', pair: 'a-vs-b' }]);
	for (const [lang, root] of [
		['fr', '/fr'],
		[undefined, '']
	])
		assert.deepEqual(load({ params: { lang, pair: 'a-vs-b' } }), {
			path: '/compare/a-vs-b',
			reviewed: 'day',
			words,
			head: {
				language: lang,
				path: '/compare/a-vs-b',
				title: 'T',
				description: 'D',
				modified: 'day',
				jsonld: [
					{
						trail: [
							{ name: `${lang}:compare.subnav.label`, path: `${root}/compare` },
							{ name: 'H', path: `${root}/compare/a-vs-b` }
						]
					},
					{ items: ['q'] }
				]
			}
		});
	assert.throws(() => load({ params: { pair: 'none' } }), { status: 404 });
});

test('a legal page exists only once the publisher approved them', async () => {
	const legal = {
		'#lib/server/legal.server.js': {
			LEGAL_PAGES: ['notice', 'privacy'],
			legalPage: (language, name) => ({ title: `${language} ${name}`, description: 'D' })
		}
	};
	const path = `${PAGES}/legal/[page]/+page.server.js`;
	const published = await loadRoute(path, {
		...legal,
		'#lib/navigation.js': { LEGAL_PUBLISHED: true }
	});
	assert.deepEqual(published.entries(), [
		{ page: 'notice', lang: undefined },
		{ page: 'privacy', lang: undefined },
		{ page: 'notice', lang: 'fr' },
		{ page: 'privacy', lang: 'fr' }
	]);
	assert.deepEqual(published.load({ params: { page: 'privacy' } }), {
		title: 'en privacy',
		description: 'D',
		head: {
			language: undefined,
			path: '/legal/privacy',
			title: 'en privacy — Site',
			description: 'D'
		}
	});
	assert.equal(published.load({ params: { page: 'notice', lang: 'fr' } }).title, 'fr notice');
	assert.throws(() => published.load({ params: { page: 'other' } }), { status: 404 });
	const draft = await loadRoute(path, {
		...legal,
		'#lib/navigation.js': { LEGAL_PUBLISHED: false }
	});
	assert.deepEqual(draft.entries(), []);
});

test('each Learn list asks its own folder of the content', async () => {
	const asked = [];
	const doubles = {
		'#lib/server/learn.server.js': {
			card: (language, folder, slug) => (asked.push(folder), { ...CARDS[slug], slug }),
			posts: () => [],
			slugs: (language, folder) => (asked.push(`list ${folder}`), ['a']),
			glossarySet: () => ({ name: 'n', description: 'd' })
		},
		'#lib/server/reading.server.js': { glossaryJsonld: () => [] }
	};
	for (const [route, expected] of [
		['learn', ['list articles', 'articles', 'list layouts', 'list glossary']],
		['learn/glossary', ['list glossary', 'glossary']],
		['learn/layouts', ['list layouts', 'layouts']]
	]) {
		const { load } = await loadRoute(`${PAGES}/${route}/+page.server.js`, doubles);
		asked.length = 0;
		load({ params: {} });
		assert.deepEqual(asked, expected, route);
	}
});
