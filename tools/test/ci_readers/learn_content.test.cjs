// tools/test/ci_readers/learn_content.test.cjs

/**
 * ==============================================================================
 * MODULE: Learn Content Checker Tests
 * DESCRIPTION:
 * A page of each kind is accepted, and each change that breaks the contract of the Learn
 * section gives its own problem and no other.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { KINDS, checkFile, splitFrontMatter } = require('../lib/learn-content-check.cjs');

const TODAY = '2026-01-03';
const FILES = { 'notes/a.md': 'The topic starts here, 5 lines.' };
const known = {
	slugs: {
		articles: new Set(['what-is-x']),
		glossary: new Set(['roll', 'sfb']),
		posts: new Set(['news']),
		layouts: new Set(['qwerty'])
	},
	planned: {
		articles: new Set(['later']),
		glossary: new Set(),
		posts: new Set(),
		layouts: new Set()
	},
	pages: new Set(['lab']),
	demos: new Set(['taps']),
	figures: new Map([['changes', ['printed', 'active']]]),
	dataKeys: new Set(['ergopti.sfb']),
	languages: new Set(['en', 'fr']),
	measured: new Set(['qwerty']),
	today: TODAY,
	readRepoFile(path) {
		assert.equal(typeof path, 'string', 'only a path is read');
		return FILES[path] ?? null;
	}
};
const SOURCE = { title: 'A source', url: 'https://example.org/a', accessed: TODAY };
const COMMON = {
	locale: 'en',
	title: 'What is a roll?',
	summary: 'Two keys typed in one gesture.',
	description: 'What a roll is on a keyboard, with an example on QWERTY.',
	sources: [SOURCE],
	last_reviewed: TODAY
};
/** A valid page of each kind, beside the folder and the name of its file. */
const PAGES = {
	term: ['glossary', 'sfb', { term: 'Roll', category: 'metrics' }],
	article: ['articles', 'what-is-x', {}],
	post: ['posts', 'news', { history: [{ path: 'notes/a.md', text: 'topic starts' }] }],
	layout: ['layouts', 'qwerty', { layout: 'QWERTY', made_for: ['en'], measured: 'qwerty' }]
};

/** The problems of a page with some keys changed, one set to undefined left out. */
function problems(type, changes = {}, { body = 'Detail.', ...file } = {}) {
	const [kind, slug, own] = PAGES[type];
	const front = Object.entries({ type, slug, ...COMMON, ...own, ...changes })
		.filter(([, value]) => value !== undefined)
		.map(([key, value]) => `${key}: ${JSON.stringify(value)}`);
	const text = `---\n${front.join('\n')}\n---\n${body}\n`;
	return checkFile({ kind, locale: 'en', name: `${slug}.md`, text, ...file }, known);
}
/** Asserts the problems each of some changes gives to a page. */
function gives(type, cases) {
	for (const [changes, ...expected] of cases)
		assert.deepEqual(problems(type, changes), expected, `${type} ${JSON.stringify(changes)}`);
}
const inBody = (cases, type = 'term') => {
	for (const [body, ...expected] of cases)
		assert.deepEqual(problems(type, {}, { body }), expected, body);
};

test('a page of each kind is accepted', () => {
	assert.deepEqual(
		Object.entries(KINDS),
		Object.entries(PAGES)
			.map(([type, [kind]]) => [kind, type])
			.sort(([a], [b]) => Object.keys(KINDS).indexOf(a) - Object.keys(KINDS).indexOf(b))
	);
	for (const type of Object.keys(PAGES)) assert.deepEqual(problems(type), [], type);
});

test('the front matter is a mapping between two lines at the top', () => {
	assert.deepEqual(splitFrontMatter('---\na: 2026-01-02\n---\nBody\n---\nEnd\n'), {
		data: { a: '2026-01-02' },
		body: 'Body\n---\nEnd\n'
	});
	for (const text of ['a: 1', ' ---\na: 1\n---\n', '---\na: 1\n'])
		assert.deepEqual(problems('term', {}, { text }), [
			'no front-matter block between --- lines at the top'
		]);
	for (const front of ['- a', 'words', '# nothing', '5'])
		assert.deepEqual(problems('term', {}, { text: `---\n${front}\n---\n` }), [
			'the front-matter is not a mapping'
		]);
});

test('each key a page needs is asked for, absent, null or empty', () => {
	const every = ['type', 'slug', 'locale', 'title', 'summary', 'description', 'sources'];
	for (const [type, own] of [
		['article', []],
		['post', []],
		['term', ['term', 'category']],
		['layout', ['layout', 'made_for', 'measured']]
	])
		for (const key of [...every, 'last_reviewed', ...own])
			assert.deepEqual(problems(type, { [key]: undefined }), [`missing ${key}`], `${type} ${key}`);
	for (const value of [null, ''])
		assert.ok(problems('term', { term: value }).includes('missing term'), String(value));
});

test('a page is where its type, its slug and its locale say', () => {
	gives('article', [
		[{ type: 'post' }, 'type post in articles/'],
		[{ slug: 'other' }, 'slug other is not the file name'],
		[{ locale: 'de' }, 'locale de in en/']
	]);
	for (const slug of ['Upper', 'a_b', 'a--b', '-a', 'a-'])
		assert.deepEqual(problems('article', { slug }, { name: `${slug}.md` }), [
			`file name ${slug}.md is not a slug`
		]);
	assert.deepEqual(problems('article', { slug: 'a.md-b' }, { name: 'a.md-b' }), [
		'file name a.md-b is not a slug'
	]);
});

test('the title, the summary and the description keep their lengths', () => {
	const words = (length) => 'word '.repeat(length / 5 - 1).padEnd(length - 1, 'x') + '.';
	const sentences = (length) => 'Six short words of a line. '.repeat(20).slice(0, length - 1) + '.';
	gives('article', [
		[{ title: 'x'.repeat(10) }],
		[{ title: 'x'.repeat(65) }],
		[{ title: 'x'.repeat(9) }, 'title not 10–65 characters'],
		[{ title: 'x'.repeat(66) }, 'title not 10–65 characters'],
		[{ description: words(50) }],
		[{ description: words(160) }],
		[{ description: words(50).slice(1) }, 'description not 50–160 characters'],
		[{ description: `x${words(160)}` }, 'description not 50–160 characters'],
		[{ summary: sentences(320) }],
		[{ summary: sentences(321) }, 'summary over 320 characters'],
		[
			{ title: 5, summary: 6, description: 7 },
			'title is not a string',
			'summary is not a string',
			'description is not a string'
		]
	]);
	gives('term', [
		[{ title: 'x' }],
		[{ title: 'x'.repeat(66) }, 'title not 1–65 characters'],
		[{ title: '' }, 'missing title', 'title not 1–65 characters']
	]);
});

test('a summary is plain text, and a full sentence for a term', () => {
	for (const mark of ['*a*.', '_a_.', '`a`.', '[a.', 'a].', 'a](b).'])
		gives('term', [[{ summary: mark }, 'summary holds Markdown']]);
	gives('term', [
		[{ summary: 'Two keys. ' }],
		[{ summary: 'Two keys' }, 'a term summary is a sentence ending with a period'],
		[
			{ summary: `${'a '.repeat(29)}b.` },
			`summary: a sentence of 30 words, over 29: « ${'a '.repeat(29)}b.… »`
		]
	]);
	gives('article', [[{ summary: 'Two keys' }]]);
});

test('a page has sources, each with a title, a secure address and a past date', () => {
	const none = 'sources is not a non-empty list';
	const source = (changes) => [{ sources: [SOURCE, { ...SOURCE, ...changes }] }];
	gives('article', [
		[{ sources: [] }, none],
		[{ sources: 'words' }, none],
		[{ sources: { title: 'a' } }, none],
		[...source({ title: '' }), 'source 2 has no title'],
		[...source({ title: 5 }), 'source 2 has no title'],
		[...source({ url: 'http://example.org' }), 'source 2 has no https url'],
		[...source({ url: 'see https://example.org' }), 'source 2 has no https url'],
		[...source({ url: 'https://example.org/a b' }), 'source 2 has no https url'],
		[...source({ url: ['https://example.org/a'] }), 'source 2 has no https url'],
		[...source({ accessed: undefined }), 'source 2 has no past accessed date'],
		[...source({ accessed: '2026-01-04' }), 'source 2 has no past accessed date'],
		[
			{ sources: [null] },
			'source 1 has no title',
			'source 1 has no https url',
			'source 1 has no past accessed date'
		]
	]);
});

test('a review date is a real day, today at the latest', () => {
	gives('article', [
		[{ last_reviewed: '2025-12-31' }],
		[{ last_reviewed: '2024-02-29' }],
		...[
			'2026-01-04',
			'2025-02-29',
			'2025-13-01',
			'2025-1-01',
			'12025-01-01',
			'+012025-01',
			'soon'
		].map((date) => [
			{ last_reviewed: date },
			`last_reviewed ${date} is not a past YYYY-MM-DD date`
		])
	]);
});

test('no page types the date it was published or changed', () => {
	for (const key of ['published', 'date', 'date_published', 'datePublished', 'updated', 'modified'])
		gives('article', [
			[{ [key]: '2026-01-02' }, `${key} is a typed date; dates come from the Git history at build`]
		]);
});

test('a term has a known category and demo, and aliases that are texts', () => {
	for (const category of [
		'metrics',
		'ergonomics',
		'hardware',
		'operating-systems',
		'input',
		'text-expansion',
		'layouts',
		'typing'
	])
		gives('term', [[{ category }]]);
	const list = 'aliases is not a list of strings';
	gives('term', [
		[{ category: 'nope' }, 'unknown category nope'],
		[{ aliases: ['a', 'b'], demo: 'taps' }],
		[{ aliases: ['a', 5] }, list],
		[{ aliases: 'a' }, list],
		[{ demo: 'nope' }, 'unknown demo nope']
	]);
	gives('article', [[{ category: 'nope', aliases: 5, demo: 'nope' }]]);
});

test('a post is dated by phrases of the repository, and it alone', () => {
	const history = (entry) => ({ history: [{ path: 'notes/a.md', text: 'topic' }, entry] });
	const only = ['only a post has a history or a changelog list'];
	gives('article', [
		[{ history: [] }, ...only],
		[{ changelog: [] }, ...only]
	]);
	gives('post', [
		[{ history: undefined }, 'a post needs a history list'],
		[{ history: [] }, 'a post needs a history list'],
		[{ history: 'notes/a.md' }, 'a post needs a history list'],
		[history(null), 'history 2 names no repository file'],
		[history({ text: 'topic' }), 'history 2 names no repository file'],
		[history({ path: 5, text: 'topic' }), 'history 2 names no repository file'],
		[history({ path: 'notes/b.md', text: 'topic' }), 'history 2 names no repository file'],
		[history({ path: 'notes/a.md', text: 'nope' }), 'history 2 text is not in notes/a.md'],
		[history({ path: 'notes/a.md', text: '' }), 'history 2 text is not in notes/a.md'],
		[history({ path: 'notes/a.md', text: 5 }), 'history 2 text is not in notes/a.md'],
		[history({ path: 'notes/b.md', text: 'topic', removed: true })],
		[
			history({ path: 'notes/a.md', text: 'topic', removed: true }),
			'history 2 says notes/a.md is removed'
		],
		[
			history({ path: 'notes/b.md', text: 'topic', removed: 'yes' }),
			'history 2 says notes/b.md is removed'
		],
		[history({ path: 'notes/b.md', removed: true }), 'history 2 says notes/b.md is removed'],
		[history({ text: 'topic', removed: true }), 'history 2 says undefined is removed'],
		[{ changelog: ['2.1', '2.1.0', 2.1] }],
		...['2', '2.1.0.4', 'v2.1', '2.1-beta'].map((version) => [
			{ changelog: ['2.1', version] },
			'changelog is not a list of versions'
		]),
		[{ changelog: '2.1' }, 'changelog is not a list of versions']
	]);
});

test('a layout is measured in languages the measures cover, or says it is not', () => {
	const list = 'made_for is not a list of languages the measures cover';
	gives('layout', [
		[{ made_for: ['en', 'fr'], measured: 'none' }],
		[{ made_for: ['en', 'xx'] }, list],
		[{ made_for: 'en' }, list],
		[{ measured: 'nope' }, 'measured nope is not in layout_metrics_selection.json']
	]);
	gives('article', [[{ made_for: 'xx', measured: 'nope' }]]);
});

test('the terms, pages and articles a page names exist', () => {
	gives('term', [
		[{ related_terms: ['roll'], related: ['article:what-is-x', 'post:news', 'layout:qwerty'] }],
		[{ related: ['article:later'], pages: ['lab'] }],
		[{ related_terms: ['roll', 'nope'] }, 'related term nope does not exist'],
		[{ related_terms: ['roll', 'sfb'] }, 'a term lists itself as related'],
		[
			{ related_terms: 'sfb' },
			'related term s does not exist',
			'related term f does not exist',
			'related term b does not exist'
		],
		...['article:nope', 'term:roll', 'page:lab', 'what-is-x'].map((reference) => [
			{ related: [reference] },
			`related ${reference} does not exist`
		]),
		[{ pages: ['lab', 'nope'] }, 'unknown page nope']
	]);
	const article = problems(
		'article',
		{ slug: 'roll', related_terms: ['roll'] },
		{ name: 'roll.md' }
	);
	assert.deepEqual(article, [], 'an article may be named like the term it explains');
});

test('each link of the body resolves', () => {
	inBody([
		['[a](term:roll) [b](article:later) [c](post:news) [d](layout:qwerty) [e](page:lab)'],
		[
			'[a](term:roll#part) [b](page:lab#part)',
			'link term:roll#part does not exist',
			'link page:lab#part does not exist'
		],
		['[a](term:nope)', 'link term:nope does not exist'],
		['[a](article:roll)', 'link article:roll does not exist'],
		['[a](page:roll)', 'link page:roll does not exist'],
		[
			'[a](post:nope) [b](layout:nope)',
			'link post:nope does not exist',
			'link layout:nope does not exist'
		]
	]);
});

test('each generated value, demo and figure of the body exists', () => {
	inBody([
		['{{data:ergopti.sfb}}'],
		['{{data:nope}}', 'data key nope is not in data-keys.json'],
		['::demo{name="taps"}  '],
		['::demo{name="nope"}', 'unknown demo nope'],
		['::demo{name="taps" x="y"}', 'malformed demo line ::demo{name="taps" x="y"}'],
		['A ::demo is a line.'],
		['::figure{name="changes" active="a" printed="b"}  '],
		['::figure{active="a" name="changes" printed="b"}'],
		['::figure{name="nope" printed="b"}', 'unknown figure nope'],
		['::figure{printed="b"}', 'unknown figure undefined'],
		['::figure{name="changes" active="a"}', 'figure changes takes printed, active'],
		['::figure{name="changes" active="a" other="b"}', 'figure changes takes printed, active'],
		[
			'::figure{name="changes" active="a" printed="b" other="c"}',
			'figure changes takes printed, active'
		],
		['::figure{name=changes}', 'malformed figure line ::figure{name=changes}'],
		['A ::figure is a line.']
	]);
});

test('an article asks its headings, and no page repeats its title', () => {
	const title = 'the body has a first-level heading; the title is the page heading';
	inBody(
		[
			['## Why?\n### Because\n## How? {#how-2}\n## Who?  '],
			['## Because', 'heading "Because" is not a question'],
			['## Because {#why}', 'heading "Because" is not a question'],
			['## Why? {#Why}', 'heading "Why? {#Why}" is not a question'],
			['Words.\n# Title', title]
		],
		'article'
	);
	inBody([['## Because'], ['# Title', title]]);
});

test('only an article in another language than English is written alone', () => {
	const refused = 'translates: none is for an article written in another language than English';
	const french = {
		locale: 'fr',
		translates: 'none',
		title: 'Que veut dire roulement ?',
		description: 'Ce que veut dire un roulement au clavier, avec un exemple sur AZERTY.'
	};
	assert.deepEqual(problems('article', french, { locale: 'fr' }), []);
	assert.deepEqual(problems('term', french, { locale: 'fr' }), [refused]);
	assert.deepEqual(problems('article', { translates: 'none' }), [refused]);
	assert.deepEqual(problems('article', { translates: 'other' }), []);
	assert.deepEqual(problems('article', french, { locale: 'fr', body: 'Et vous.' }), [
		'« vous » addresses the reader'
	]);
});
