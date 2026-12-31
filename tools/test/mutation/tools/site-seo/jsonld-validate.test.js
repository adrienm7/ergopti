// tools/test/mutation/tools/site-seo/jsonld-validate.test.js

/**
 * ==============================================================================
 * MODULE: Site SEO JSON-LD Validation Mutation Suite
 * DESCRIPTION:
 * The validator of a parsed JSON-LD document: its context, the properties each
 * type needs, references, breadcrumb order and FAQ questions.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';

import * as ld from '../../../../site-seo/lib/jsonld.js';

const document = (node) => ({ '@context': 'https://schema.org', ...node });
const problems = (node) => ld.validateJsonLd(document(node));

test('validate: context and roots', () => {
	const context = '@context must be https://schema.org';
	for (const good of [
		'https://schema.org',
		'http://schema.org/',
		'https://schema.org/',
		'http://schema.org'
	])
		assert.deepEqual(ld.validateJsonLd({ '@context': good, '@type': 'X' }), [], good);
	for (const bad of [
		undefined,
		['https://schema.org'],
		'https://schema.org/x',
		'xhttps://schema.org',
		'https://schemaxorg'
	])
		assert.deepEqual(ld.validateJsonLd({ '@context': bad, '@type': 'X' }), [context], String(bad));
	for (const root of [null, 0, 'x'])
		assert.deepEqual(ld.validateJsonLd(root), ['a JSON-LD root is not an object']);
	assert.deepEqual(ld.validateJsonLd([null, document({})]), [
		'a JSON-LD root is not an object',
		'$: node has no @type'
	]);
	assert.deepEqual(
		problems({ '@graph': [{ '@type': 'X' }, { name: 'n' }, null, 'text', { name: 'm' }] }),
		['$: node has no @type', '$: node has no @type']
	);
	// Only the nodes of the graph need a type, not the values of an array
	assert.deepEqual(problems({ '@type': 'X', a: [{ name: 'n' }] }), []);
	assert.deepEqual(problems({ '@graph': 'x' }), ['$: node has no @type']);
});

test('validate: every required property of every type', () => {
	// Each row: a type, then the properties it needs.
	const required = [
		'SoftwareApplication name applicationCategory operatingSystem offers',
		'WebApplication name applicationCategory operatingSystem offers',
		'SoftwareSourceCode name codeRepository',
		'FAQPage mainEntity',
		'Question name acceptedAnswer',
		'Answer text',
		'HowTo name step',
		'HowToStep text',
		'BreadcrumbList itemListElement',
		'ListItem position name',
		'Organization name url',
		'Person name',
		'WebSite name url',
		'Dataset name description',
		'Article headline author',
		'TechArticle headline author',
		'DefinedTermSet name hasDefinedTerm',
		'DefinedTerm name description',
		'Offer price priceCurrency'
	];
	for (const [type, ...properties] of required.map((row) => row.split(' '))) {
		for (const value of [undefined, null, '', []])
			assert.deepEqual(
				problems({
					'@type': type,
					...Object.fromEntries(properties.map((property) => [property, value]))
				}),
				properties.map((property) => `$ (${type}): missing ${property}`),
				`${type} ${value}`
			);
		assert.deepEqual(
			problems({
				'@type': type,
				...Object.fromEntries(properties.map((property) => [property, 0]))
			}),
			[],
			type
		);
	}
});

test('validate: an article has no date, another page may', () => {
	const dates = ['datePublished', 'dateModified', 'dateCreated'];
	for (const type of ['Article', 'TechArticle', 'BlogPosting', 'NewsArticle'])
		for (const date of dates)
			assert.deepEqual(
				problems({ '@type': type, headline: 'h', author: 'a', [date]: undefined }),
				[`$ (${type}): ${date} dates an article`],
				type
			);
	assert.deepEqual(problems({ '@type': 'WebPage', dateModified: '2026' }), []);
});

test('validate: references, nesting and paths', () => {
	assert.deepEqual(problems({ '@type': 'X', a: { '@id': 'i' } }), []);
	// A lone @type is not a reference, nor is a typed node with its id
	assert.deepEqual(problems({ '@type': 'X', a: { '@type': 'Person' } }), [
		'$.a (Person): missing name'
	]);
	assert.deepEqual(problems({ '@type': 'X', a: [{ '@type': 'Person', '@id': 'i' }] }), [
		'$.a[0] (Person): missing name'
	]);
	assert.deepEqual(problems({ '@type': 'X', a: { b: { '@type': 'Answer' } } }), [
		'$.a.b (Answer): missing text'
	]);
	// A top-level reference still has no type; a non-string @id is no reference
	assert.deepEqual(
		ld.validateJsonLd({ '@graph': [{ '@id': 'i' }], '@context': 'https://schema.org' }),
		['$: node has no @type']
	);
	assert.deepEqual(problems({ '@type': ['Person'] }), []);
	// The context is data about the document, never a node
	assert.deepEqual(ld.validateJsonLd({ '@context': { '@type': 'Person' }, '@type': 'X' }), [
		'@context must be https://schema.org'
	]);
});

test('validate: breadcrumb order and URLs', () => {
	const item = (position, url) => ({ '@type': 'ListItem', position, name: 'n', item: url });
	const list = (...itemListElement) => problems({ '@type': 'BreadcrumbList', itemListElement });
	assert.deepEqual(list(item(1, 'u'), item(2)), []);
	assert.deepEqual(list(item(2, 'u'), item(2, 'u')), [
		'$ (BreadcrumbList): position 1 is out of order'
	]);
	assert.deepEqual(list(item(1), item(2)), ['$ (BreadcrumbList): item 1 has no URL']);
	assert.deepEqual(list(null, item(2)), [
		'$ (BreadcrumbList): position 1 is out of order',
		'$ (BreadcrumbList): item 1 has no URL'
	]);
	assert.deepEqual(problems({ '@type': 'BreadcrumbList', itemListElement: 'x' }), []);
	assert.deepEqual(problems({ '@type': 'ItemList', itemListElement: [item(5)] }), []);
});

test('faqQuestions finds every named question', () => {
	const found = ld.faqQuestions({
		a: [{ '@type': 'Question', name: 'one', b: { '@type': 'Question', name: 'two' } }],
		c: { '@type': 'Question', name: 3 },
		d: { '@type': 'Answer', name: 'no' },
		e: null,
		f: 'x'
	});
	assert.deepEqual(found, ['one', 'two']);
});
