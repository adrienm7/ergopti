// tools/test/svelte-site/server/site-routes-pages-learn.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Reading, Legal And Home Page Loads
 * DESCRIPTION:
 * What the learn, legal, playground and home pages hand to their page, the data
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
	catalogue
} from '../support/site-page-doubles.mjs';
import { headDouble, i18nDouble, loadSite } from '../support/site-routes-loader.mjs';
import { up } from '../support/site-specifiers.mjs';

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
			layouts: 2,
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
		[`${up(3)}content/data/catalog/app_figures.json`]: { figures: ['fig'] },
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
				'what-is-keyboard-layout-optimization',
				'typing-ergonomics-and-rsi'
			].map((slug) => `${language}/articles/${slug}`)
		});
});
