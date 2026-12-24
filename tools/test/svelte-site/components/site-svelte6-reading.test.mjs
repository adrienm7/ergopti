// tools/test/svelte-site/components/site-svelte6-reading.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Reading Page Mutation Tests
 * DESCRIPTION:
 * Renders the frame of an article with every optional part and with none, in a
 * time zone west of UTC, and reads its links, dates and lists.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { elements, openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';

// A day written without its UTC time zone would show as the day before here.
process.env.TZ = 'America/Los_Angeles';

const TRANSLATOR = {
	pageTranslator: () => ({
		locale: 'fr-FR',
		t: (key, values) => (values ? `${key}${JSON.stringify(values)}` : `[${key}]`),
		link: (route) => ({ href: `L:${route}` })
	})
};

const BARE = {
	folder: 'articles',
	title: 'Title',
	aliases: [],
	summary: 'Summary',
	published: '',
	minutes: 7,
	reviewed: '2026-04-02',
	contents: [],
	html: '<em>prose</em>',
	quotes: [],
	terms: [],
	related: [],
	sources: []
};

const FULL = {
	...BARE,
	aliases: ['a', 'b'],
	published: '2026-03-01',
	contents: [
		{ id: 'first', text: 'First' },
		{ id: 'second', text: 'Second' }
	],
	quotes: ['one', 'two'],
	terms: [
		{ href: '/g/x', title: 'X' },
		{ href: '/g/y', title: 'Y' }
	],
	related: [{ href: '/r', title: 'R' }],
	sources: [
		{ url: 'https://s1', title: 'S1', publisher: 'Pub', accessed: '2026-05-06' },
		{ url: 'https://s2', title: 'S2', accessed: '2026-07-08' }
	]
};

const texts = (html, name) => elements(html, name).map((element) => element.text);
const links = (html) => elements(html, 'a').map((a) => [a.attributes.href, a.text]);

await run('site reading page', async () => {
	const site = openSite({ stubs: { 'lib/i18n/page.js': TRANSLATOR } });
	const render = (page) => site.render('lib/components/site/Reading.svelte', { page });

	for (const [folder, href, label] of [
		['articles', 'L:/learn', '[learn.name]'],
		['glossary', 'L:/learn/glossary', '[learn.glossary]'],
		['posts', 'L:/learn/blog', '[learn.blog]']
	]) {
		const { html } = await render({ ...BARE, folder });
		assert.deepEqual(links(html), [[href, label]], folder);
	}

	const bare = await render(BARE);
	const preload = elements(bare.head, 'link')[0].attributes;
	assert.match(preload.href, /^\/@site\/.*instrument-serif-latin-400-normal\.woff2$/);
	assert.deepEqual(texts(bare.html, 'p'), [
		'[learn.name]',
		'Summary',
		'learn.reading{"count":7} · [learn.reviewed] 2 avril 2026'
	]);
	assert.deepEqual(texts(bare.html, 'h2'), ['[learn.sources]']);
	assert.deepEqual(texts(bare.html, 'li'), []);
	assert.equal(elements(bare.html, 'nav').length, 0);
	assert.equal(elements(bare.html, 'em')[0].text, 'prose');
	assert.deepEqual(
		elements(bare.html, 'time').map((time) => [time.attributes.datetime, time.text]),
		[['2026-04-02', '2 avril 2026']]
	);

	const full = await render(FULL);
	assert.deepEqual(texts(full.html, 'p'), [
		'[learn.name]',
		'learn.aliases{"names":"a, b"}',
		'Summary',
		'[learn.published] 1 mars 2026 · learn.reading{"count":7} · [learn.reviewed] 2 avril 2026'
	]);
	assert.deepEqual(
		elements(full.html, 'time').map((time) => time.attributes.datetime),
		['2026-03-01', '2026-04-02']
	);
	assert.equal(texts(full.html, 'summary')[0], '[learn.contents]');
	assert.deepEqual(texts(full.html, 'h2'), [
		'[learn.quotes.title]',
		'[learn.terms]',
		'[learn.related]',
		'[learn.sources]'
	]);
	assert.deepEqual(links(full.html), [
		['L:/learn', '[learn.name]'],
		['#first', 'First'],
		['#second', 'Second'],
		['#quote-1', 'learn.quotes.back{"count":1}'],
		['#quote-2', 'learn.quotes.back{"count":2}'],
		['L:/g/x', 'X'],
		['L:/g/y', 'Y'],
		['L:/r', 'R'],
		['https://s1', 'S1'],
		['https://s2', 'S2']
	]);
	assert.deepEqual(
		elements(full.html, 'li')
			.map((li) => li.attributes.id)
			.filter(Boolean),
		['original-1', 'original-2']
	);
	assert.deepEqual(texts(full.html, 'q'), ['one', 'two']);
	assert.deepEqual(texts(full.html, 'li').slice(-2), [
		'S1, Pub, learn.accessed{"date":"6 mai 2026"}',
		'S2, learn.accessed{"date":"8 juillet 2026"}'
	]);
});
