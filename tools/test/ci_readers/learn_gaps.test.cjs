// tools/test/ci_readers/learn_gaps.test.cjs

/**
 * ==============================================================================
 * MODULE: Learn Gate Gaps Tests
 * DESCRIPTION:
 * What the gate of the Learn pages let through: a link whose scheme the site does not know,
 * and a translation that takes a title or a summary of the English page.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { checkFile, splitFrontMatter } = require('../lib/learn-content-check.cjs');
const { printOf } = require('../lib/learn-translation-check.cjs');

const folders = () => ({
	articles: new Set(),
	glossary: new Set(),
	posts: new Set(),
	layouts: new Set()
});
const KNOWN = {
	slugs: { ...folders(), glossary: new Set(['sfb', 'roll']) },
	planned: folders(),
	pages: new Set(['lab']),
	demos: new Set(),
	figures: new Map(),
	dataKeys: new Set(),
	languages: new Set(),
	measured: new Set(),
	today: '2026-01-03',
	readRepoFile: () => null
};
const WORDS = {
	title: 'Same-finger bigram',
	term: 'Same-finger bigram',
	summary: 'Two keys typed by one finger.',
	description: 'What a same-finger bigram is, with an example on a keyboard.'
};
const FRENCH = {
	title: 'Bigramme de même doigt',
	term: 'Bigramme de même doigt',
	summary: 'Deux touches tapées par un seul doigt.',
	description: 'Ce qu’est un bigramme de même doigt, avec un exemple sur un clavier.'
};
const page = (data, body) =>
	`---\n${Object.entries(data)
		.map(([key, value]) => `${key}: ${JSON.stringify(value)}`)
		.join('\n')}\n---\n${body}\n`;
const FACTS = {
	category: 'metrics',
	sources: [{ title: 'A source', url: 'https://example.org/a', accessed: '2026-01-02' }],
	last_reviewed: '2026-01-02'
};
const english = (body) =>
	page({ type: 'term', slug: 'sfb', locale: 'en', ...WORDS, ...FACTS }, body);
const check = (text, locale = 'en', of = undefined) =>
	checkFile({ kind: 'glossary', locale, name: 'sfb.md', text, english: of }, KNOWN);

test('a link of the body has a scheme the site knows', () => {
	assert.deepEqual(
		check(english('See [a](term:roll), [b](page:lab), [c](https://example.org/x) and [d](#part).')),
		[]
	);
	for (const target of [
		'glossary:roll',
		'http://example.org/x',
		'/lab',
		'roll',
		'Term:roll',
		'layout.md'
	])
		assert.deepEqual(check(english(`See [a](${target}).`)), [
			`link ${target} has no scheme the site knows`
		]);
});

test('a link to a heading of another page is refused: the site looks its whole target up', () => {
	assert.deepEqual(check(english('See [a](term:roll#why) and [b](page:lab#top).')), [
		'link term:roll#why does not exist',
		'link page:lab#top does not exist'
	]);
});

test('a translation holds each of the words the English page has', () => {
	const source = english('Two keys.');
	const front = {
		type: 'term',
		slug: 'sfb',
		locale: 'fr',
		translates: printOf(splitFrontMatter(source))
	};
	const translation = (words) => page({ ...front, ...words }, 'Deux touches.');
	assert.deepEqual(check(translation(FRENCH), 'fr', source), []);
	for (const key of Object.keys(FRENCH)) {
		const { [key]: _, ...others } = FRENCH;
		assert.deepEqual(check(translation(others), 'fr', source), [`${key} is not translated`]);
		assert.deepEqual(
			check(translation({ ...FRENCH, [key]: '' }), 'fr', source).filter((problem) =>
				problem.endsWith('is not translated')
			),
			[`${key} is not translated`]
		);
	}
});
