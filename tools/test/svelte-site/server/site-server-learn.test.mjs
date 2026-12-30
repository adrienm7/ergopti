// tools/test/svelte-site/server/site-server-learn.test.mjs

/**
 * ==============================================================================
 * MODULE: Learn Content Reader Behavior
 * DESCRIPTION:
 * Runs lib/server/learn.server.js over a few pages written here and holds the
 * HTML, the cards and the refusals to their exact value.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { globOf, loadServerModule } from '../support/mutation-site-server-loader.mjs';
import { up } from '../support/site-specifiers.mjs';

const FILES = `${up(2)}content/learn/*/*/*.md`;
const SETS = `${up(2)}content/learn/*/glossary-set.json`;
const NBSP = '\u00a0';

const page = (front, body) => `---\n${front}\n---\n${body}`;
const file = (path, raw) => [`${up(2)}content/learn/${path}`, { raw, value: { wrong: true } }];
const words = (count) => Array.from({ length: count }, () => 'w').join('  ');

const dataValues = {
	'a.number': 1234,
	'a.text': 'plain',
	'a.share': 12,
	'platforms.os.badge': 'beta',
	'platforms.done.badge': '',
	'badge.not': 'word',
	'a.zero': 0
};
const fakes = {
	'$app/paths': { resolve: (path) => `[${path}]` },
	[`${up(2)}content/learn/pages.json`]: {
		default: { lab: { route: '/lab', title: 'The lab' } }
	},
	[`${up(2)}content/learn/statuses.json`]: {
		default: { en: { beta: 'In beta' }, fr: { beta: 'En bêta' } }
	},
	'../i18n/index.js': {
		translator: (language) => ({
			t: (key, vars) => {
				if (key === 'learn.percentage') return `${vars.value} %`;
				return `${language}:${key}${vars ? `(${vars.count})` : ''}`;
			},
			number: (value) => `n${value}`
		})
	},
	'../i18n/languages.js': {
		DEFAULT_LANGUAGE: 'en',
		inLanguage: (language, route) => ({ path: `/${language}${route}` })
	},
	// Demos and figures have tests of their own: here a demo only takes its place.
	'./learn-demos.server.js': { learnDemo: () => '' },
	'./learn-figures.server.js': { learnFigure: () => '' },
	'./data.server.js': {
		dataDigits: () => undefined,
		dataValue: (key) => dataValues[key],
		isPercentage: (key) => key === 'a.share',
		requiredValue: (key) => dataValues[key]
	}
};

const load = (files, sets = []) =>
	loadServerModule(
		'learn.server.js',
		fakes,
		globOf({ [FILES]: Object.fromEntries(files), [SETS]: Object.fromEntries(sets) })
	);

const BODY = [
	'## Éléphant & Co. — 2!',
	'',
	'### Smaller {{data:a.number}}',
	'',
	'::demo{name="keyboard"}',
	'',
	'See [ours](term:layer), [next](article:second), [news](article:beta), [the lab](page:lab),',
	'[later](term:planned), [web](http://x.test/a), [safe](https://x.test/b) and [here](#http:x).',
	'',
	'Values : {{data:a.number}}, {{data:a.text}}, {{data:a.share}}, {{data:platforms.os.badge}}{{data:platforms.done.badge}},',
	'{{data:badge.not}}, {{data:a.zero}}, {{data:a.none}}.',
	'',
	'Said “un” {en:  first  one}  and “deux” {en: second',
	'one} {fr: French original} end : `a : b`',
	'',
	'## Table : deux',
	'',
	'| H : 1 | H2 |',
	'| --- | --- |',
	'| r : 1 | c **x** |',
	'| r2 | c2 |',
	'',
	'| A |',
	'| - |',
	'| b |'
].join('\n');

const files = [
	file(
		'en/articles/first.md',
		page(
			[
				'title: First',
				'summary: Sum',
				'description: Desc',
				'category: typing',
				'aliases: [One, Uno]',
				'last_reviewed: 2026-01-01',
				'sources:',
				'  - {title: T1, url: "https://s.test/1", publisher: P1, accessed: 2026-01-01}',
				'  - {title: T2, url: "https://s.test/2", accessed: 2026-01-02}',
				'related_terms: [layer, planned]',
				'related: ["article:second", "term:planned", "page:lab"]'
			].join('\n'),
			BODY
		)
	),
	file('en/articles/second.md', page('title: Second\nsummary: S2\nsources: []', words(329))),
	file('en/articles/third.md', page('title: Third\nsources: []', words(330))),
	file('en/articles/x.mdy.md', page('title: Odd\nsources: []', 'a\n\n---\n\nb')),
	file(
		'en/glossary/layer.md',
		page('title: What a layer is\nterm: Layer\nsummary: L\nsources: []', 'x')
	),
	file('en/articles/beta.md', page('title: News', 'x')),
	file('fr/articles/first.md', page('title: "Premier : un"\nsummary: Résumé', BODY)),
	file('fr/glossary/layer.md', page('title: Couche\nterm: Couche', 'x'))
];
const learn = await load(files, [
	[
		`${up(2)}content/learn/en/glossary-set.json`,
		{ value: { name: 'Words : all', description: 'D' } }
	],
	[
		`${up(2)}content/learn/fr/glossary-set.json`,
		{ value: { name: 'Mots : tous', description: 'D' } }
	]
]);

const HTML = (language, nbsp) => {
	const at = (path) => `[/${language}${path}]`;
	const quotes = (n, key) =>
		` <a class="original" id="quote-${n}" href="#original-${n}">(${language}:learn.quotes.${key}(${n}))</a>`;
	const label = (n) => `${language}:learn.table(${n})`;
	const en = language === 'en';
	return [
		'<h2 id="elephant-co-2">Éléphant &amp; Co. — 2!</h2>\n',
		'<h3 id="smaller-n1234">Smaller n1234</h3>\n',
		`<p>See <a href="${at('/learn/glossary/layer')}">ours</a>, `,
		en ? `<a href="${at('/learn/second')}">next</a>` : 'next',
		', ',
		en ? `<a href="${at('/learn/beta')}">news</a>` : 'news',
		`, <a href="${at('/lab')}">the lab</a>,\n`,
		'later, <a href="http://x.test/a" rel="external">web</a>, ',
		'<a href="https://x.test/b" rel="external">safe</a> and <a href="#http:x">here</a>.</p>\n',
		`<p>Values${nbsp}: n1234, plain, n12${nbsp}%, (${en ? 'In beta' : 'En bêta'}),\n`,
		`word, n0, <mark>${language}:learn.pending</mark>.</p>\n`,
		'<p>Said “un” ',
		quotes(1, 'first'),
		'  and “deux” ',
		quotes(2, 'next'),
		`  end${nbsp}: <code>a : b</code></p>\n`,
		`<h2 id="table-deux">Table${nbsp}: deux</h2>\n`,
		`<div class="scroll" role="region" tabindex="0" aria-label="${label(1)}"><table><thead><tr>`,
		`<th scope="col">H${nbsp}: 1</th><th scope="col">H2</th></tr></thead><tbody>`,
		`<tr><th scope="row">r${nbsp}: 1</th><td>c <strong>x</strong></td></tr>`,
		'<tr><th scope="row">r2</th><td>c2</td></tr></tbody></table></div>\n',
		`<div class="scroll" role="region" tabindex="0" aria-label="${label(2)}"><table><thead><tr>`,
		'<th scope="col">A</th></tr></thead><tbody><tr><th scope="row">b</th></tr></tbody></table></div>\n'
	].join('');
};

/** What a page says of its sources: not the day someone read them. */
const SOURCES = [
	{ title: 'T1', url: 'https://s.test/1', publisher: 'P1' },
	{ title: 'T2', url: 'https://s.test/2', publisher: undefined }
];

test('an English page', () => {
	const read = learn.readPage('en', 'articles', 'first');
	const { html, ...rest } = read;
	assert.deepEqual(rest, {
		href: '/learn/first',
		folder: 'articles',
		title: 'First',
		pageTitle: 'First',
		aliases: ['One', 'Uno'],
		summary: 'Sum',
		description: 'Desc',
		madeFor: undefined,
		measured: undefined,
		measuredVersion: undefined,
		sources: SOURCES,
		minutes: 1,
		terms: [{ href: '/learn/glossary/layer', title: 'Layer' }],
		related: [
			{ href: '/learn/second', title: 'Second' },
			{ href: '/lab', title: 'The lab' }
		],
		contents: [
			{ id: 'elephant-co-2', text: 'Éléphant & Co. — 2!' },
			{ id: 'table-deux', text: 'Table : deux' }
		],
		quotes: ['first one', 'second one']
	});
	assert.equal(html.replace(/\n\n+/g, '\n'), HTML('en', ' '));
});

test('a French page keeps the facts of the English one and sets its spaces', () => {
	const read = learn.readPage('fr', 'articles', 'first');
	assert.equal(read.title, `Premier${NBSP}: un`);
	assert.equal(read.summary, 'Résumé');
	assert.equal(read.description, 'Desc');
	assert.deepEqual(read.sources, SOURCES);
	assert.deepEqual(read.terms, [{ href: '/learn/glossary/layer', title: 'Couche' }]);
	assert.deepEqual(read.related, [{ href: '/lab', title: 'The lab' }]);
	assert.deepEqual(read.contents, [
		{ id: 'elephant-co-2', text: 'Éléphant & Co. — 2!' },
		{ id: 'table-deux', text: `Table${NBSP}: deux` }
	]);
	// The originals are English ones, so a French page lists them too.
	assert.deepEqual(read.quotes, ['first one', 'second one']);
	assert.equal(read.html.replace(/\n\n+/g, '\n'), HTML('fr', NBSP));
});

test('a page not written', () => {
	assert.equal(learn.readPage('en', 'articles', 'none'), null);
	assert.equal(learn.readPage('fr', 'articles', 'second'), null);
});

test('demo lines are removed only when alone on their line', async () => {
	const own = await load([
		file(
			'en/articles/d.md',
			page(
				'title: D\nsources: []',
				'::demo{name="a"}\n\n x ::demo{name="b"}\n\n::demo{name="c"} y\n\n::demo{name=""}\n\nend'
			)
		)
	]);
	assert.equal(
		own.readPage('en', 'articles', 'd').html,
		'<p>x ::demo{name=&quot;b&quot;}</p>\n<p>::demo{name=&quot;c&quot;} y</p>\n' +
			'<p>::demo{name=&quot;&quot;}</p>\n<p>end</p>\n'
	);
});

test('the reading time counts words, one minute at least', () => {
	assert.equal(learn.readPage('en', 'articles', 'second').minutes, 1);
	assert.equal(learn.readPage('en', 'articles', 'third').minutes, 2);
	assert.equal(learn.readPage('en', 'glossary', 'layer').minutes, 1);
});

test('the front-matter ends at its first closing line and only .md is cut', () => {
	const read = learn.readPage('en', 'articles', 'x.mdy');
	assert.equal(read.title, 'Odd');
	assert.equal(read.html, '<p>a</p>\n<hr>\n<p>b</p>\n');
	assert.deepEqual(read.aliases, []);
	assert.deepEqual(read.terms, []);
	assert.deepEqual(read.related, []);
});

test('a file without front-matter stops the build', async () => {
	for (const raw of ['no front-matter', 'before\n---\ntitle: x\n---\nbody'])
		await assert.rejects(load([file('en/articles/bad.md', raw)]), {
			message: `learn: ${up(2)}content/learn/en/articles/bad.md has no front-matter`
		});
});

test('slugs, glossary sets and cards', () => {
	assert.deepEqual(learn.slugs('en', 'articles'), ['beta', 'first', 'second', 'third', 'x.mdy']);
	assert.deepEqual(learn.slugs('fr', 'glossary'), ['layer']);
	assert.deepEqual(learn.slugs('fr', 'layouts'), []);
	assert.deepEqual(learn.glossarySet('en'), { name: 'Words : all', description: 'D' });
	assert.deepEqual(learn.glossarySet('fr'), { name: `Mots${NBSP}: tous`, description: 'D' });
	assert.deepEqual(learn.card('en', 'glossary', 'layer'), {
		href: '/learn/glossary/layer',
		title: 'Layer',
		summary: 'L',
		category: undefined,
		aliases: [],
		madeFor: undefined
	});
	assert.deepEqual(learn.card('en', 'articles', 'first'), {
		href: '/learn/first',
		title: 'First',
		summary: 'Sum',
		category: 'typing',
		aliases: ['One', 'Uno'],
		madeFor: undefined
	});
});

test('a glossary page is named by its term and keeps its page title', () => {
	const { title, pageTitle, href } = learn.readPage('en', 'glossary', 'layer');
	assert.deepEqual(
		{ title, pageTitle, href },
		{ title: 'Layer', pageTitle: 'What a layer is', href: '/learn/glossary/layer' }
	);
});

test('a list groups its pages by subject, then by title in its language', async () => {
	const term = (name, title, category) =>
		file(
			`fr/glossary/${name}.md`,
			page(`title: ${title}\ncategory: ${category}\ntranslates: none`, 'x')
		);
	const own = await load([
		term('a', 'Ez', 'input'),
		term('b', 'Éa', 'input'),
		term('c', 'Zz', 'layouts'),
		file('fr/articles/d.md', page('title: Other\ncategory: input\ntranslates: none', 'x'))
	]);
	const groups = own.bySubject('fr', 'glossary');
	assert.deepEqual(
		groups.map(({ id }) => id),
		own.SUBJECTS
	);
	assert.deepEqual(
		groups
			.filter(({ pages }) => pages.length)
			.map(({ id, pages }) => [id, pages.map(({ title }) => title)]),
		[
			['layouts', ['Zz']],
			['input', ['Éa', 'Ez']]
		]
	);
	const lost = await load([file('en/articles/n.md', page('title: N\ncategory: news', 'x'))]);
	assert.throws(() => lost.bySubject('en', 'articles'), {
		message: 'learn: N is in no listed subject'
	});
});
