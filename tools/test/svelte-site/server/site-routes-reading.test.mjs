// tools/test/svelte-site/server/site-routes-reading.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Reading Pages
 * DESCRIPTION:
 * The head and structured data of each Learn page, post and term, with the
 * content reader and the SEO builders replaced by doubles.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { kitDouble, loadSite } from '../support/site-routes-loader.mjs';

const pages = {
	articles: {
		href: '/learn/a',
		title: 'Short',
		pageTitle: 'Long',
		description: 'd',
		reviewed: '2026-01-02',
		sources: [{ url: 'u1', title: 'x' }, { url: 'u2' }]
	},
	posts: {
		href: '/learn/blog/p',
		title: 'Post',
		pageTitle: 'The post',
		description: 'pd',
		reviewed: '2026-02-03',
		published: '2026-02-01',
		sources: []
	},
	glossary: {
		href: '/learn/glossary/g',
		title: 'Layer',
		pageTitle: 'A layer',
		description: 'gd',
		reviewed: '2026-03-04',
		sources: []
	}
};

const asked = [];
const reading = await loadSite('lib/server/reading.server.js', {
	'@sveltejs/kit': kitDouble,
	'#site-seo/lib/jsonld.js': {
		article: (seo, node) => ({ article: node, seo }),
		breadcrumbList: (seo, trail) => ({ trail, seo }),
		definedTermSet: (seo, node) => ({ set: node, seo })
	},
	'../i18n/index.js': {
		translator: (language) => ({
			t: (key, vars) => `${language}:${key}${vars ? JSON.stringify(vars) : ''}`
		})
	},
	'./head.server.js': { pageHead: (page) => page, seo: 'seo' },
	'./learn.server.js': {
		readPage: (language, folder, slug) => (
			asked.push([language, slug]),
			slug === 'none' ? null : pages[folder]
		),
		slugs: (language, folder) => [`${language}-${folder}-1`, `${language}-${folder}-2`],
		glossarySet: (language) => ({ name: `${language} name`, description: 'words', other: 1 })
	}
});

const crumb = (name, path) => ({ name, path });

test('every page of a folder is listed in every language', () => {
	assert.deepEqual(reading.readingEntries('posts'), [
		{ slug: 'en-posts-1', lang: undefined },
		{ slug: 'en-posts-2', lang: undefined },
		{ slug: 'fr-posts-1', lang: 'fr' },
		{ slug: 'fr-posts-2', lang: 'fr' }
	]);
});

test('an article sits under Learn and is described as an article', () => {
	asked.length = 0;
	assert.deepEqual(reading.readingPage(undefined, 'articles', 'a'), {
		page: pages.articles,
		head: {
			language: 'en',
			path: '/learn/a',
			title: 'Long',
			description: 'd',
			modified: '2026-01-02',
			jsonld: [
				{
					seo: 'seo',
					trail: [
						crumb('en:site.name', '/'),
						crumb('en:learn.name', '/learn'),
						crumb('Short', '/learn/a')
					]
				},
				{
					seo: 'seo',
					article: {
						type: 'Article',
						path: '/learn/a',
						headline: 'Long',
						description: 'd',
						inLanguage: 'en',
						dateModified: '2026-01-02',
						datePublished: undefined,
						sources: ['u1', 'u2']
					}
				}
			]
		}
	});
	assert.deepEqual(asked, [['en', 'a']]);
});

test('a post sits under the blog and is a blog posting, at its French address', () => {
	const { head } = reading.readingPage('fr', 'posts', 'p');
	assert.equal(head.language, 'fr');
	assert.deepEqual(head.jsonld[0].trail, [
		crumb('fr:site.name', '/fr'),
		crumb('fr:learn.name', '/fr/learn'),
		crumb('fr:learn.blog', '/fr/learn/blog'),
		crumb('Post', '/fr/learn/blog/p')
	]);
	assert.deepEqual(head.jsonld[1].article, {
		type: 'BlogPosting',
		path: '/fr/learn/blog/p',
		headline: 'The post',
		description: 'pd',
		inLanguage: 'fr',
		dateModified: '2026-02-03',
		datePublished: '2026-02-01',
		sources: []
	});
});

test('a term is titled as a definition, under the glossary, and is no article', () => {
	const { head } = reading.readingPage('en', 'glossary', 'g');
	assert.equal(head.title, 'en:learn.term_title{"term":"Layer"}');
	assert.deepEqual(head.jsonld, [
		{
			seo: 'seo',
			trail: [
				crumb('en:site.name', '/'),
				crumb('en:learn.name', '/learn'),
				crumb('en:learn.glossary', '/learn/glossary'),
				crumb('Layer', '/learn/glossary/g')
			]
		}
	]);
});

test('a page that is not written is not found', () => {
	assert.throws(() => reading.readingPage('fr', 'articles', 'none'), { status: 404 });
});

test('the glossary index defines its set of terms', () => {
	assert.deepEqual(
		reading.glossaryJsonld('fr', [
			{ href: '/learn/glossary/home-row', title: 'Home row', summary: 's', aliases: ['h'], x: 1 }
		]),
		{
			seo: 'seo',
			set: {
				name: 'fr name',
				description: 'words',
				path: '/fr/learn/glossary',
				terms: [{ id: 'home-row', name: 'Home row', description: 's', aliases: ['h'] }]
			}
		}
	);
});
