// tools/test/mutation/tools/site-seo/jsonld.test.js

/**
 * ==============================================================================
 * MODULE: JSON-LD Builders Mutation Suite
 * DESCRIPTION:
 * Pins each node a builder returns, each value it requires, and each problem
 * the validator reports.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import * as ld from '../../../../site-seo/lib/jsonld.js';
import { rawConfig } from './lib/fixtures.js';

const C = rawConfig();
const AUTHOR = { '@id': 'https://seo.test/#author' };
const ORG = { '@id': 'https://seo.test/#organization' };
const LICENSE = 'https://forge.test/acme/LICENSE';

/**
 * Asserts a builder refuses the input once each field is emptied.
 * @param {(input: object) => object} build The builder.
 * @param {object} input A complete input.
 * @param {Record<string, string>} fields Field to the name the refusal gives.
 */
function requires(build, input, fields) {
	for (const [field, what] of Object.entries(fields))
		for (const empty of [undefined, null, '', []])
			assert.throws(
				() => build({ ...input, [field]: empty }),
				{ message: `site-seo JSON-LD: ${what} is required` },
				field
			);
}

test('stable ids, organization, person and website', () => {
	assert.equal(ld.organizationId(C), 'https://seo.test/#organization');
	assert.equal(ld.personId(C), 'https://seo.test/#author');
	assert.equal(ld.websiteId(C), 'https://seo.test/#website');
	const organization = ld.organization(C);
	assert.deepEqual(organization, {
		'@type': 'Organization',
		'@id': ORG['@id'],
		name: 'Org',
		url: 'https://org.test',
		logo: 'https://seo.test/logo.svg',
		sameAs: ['https://org.test/a'],
		founder: AUTHOR
	});
	assert.notEqual(organization.sameAs, C.organization.same_as);
	const person = ld.person(C);
	assert.deepEqual(person, {
		'@type': 'Person',
		'@id': AUTHOR['@id'],
		name: 'Ann',
		url: 'https://ann.test',
		sameAs: ['https://ann.test/a']
	});
	assert.notEqual(person.sameAs, C.author.same_as);
	const site = {
		'@type': 'WebSite',
		'@id': 'https://seo.test/#website',
		name: 'Acme',
		url: 'https://seo.test/',
		description: 'Summary of Acme.',
		inLanguage: 'en',
		publisher: ORG
	};
	assert.deepEqual(ld.website(C), site);
	assert.deepEqual(ld.website(C, { inLanguage: 'fr' }), { ...site, inLanguage: 'fr' });
});

test('webPage', () => {
	const input = { path: '/a', name: 'N', description: 'D', inLanguage: 'en' };
	const node = {
		'@type': 'WebPage',
		'@id': 'https://seo.test/a#webpage',
		url: 'https://seo.test/a',
		name: 'N',
		description: 'D',
		inLanguage: 'en',
		isPartOf: { '@id': 'https://seo.test/#website' },
		author: AUTHOR,
		publisher: ORG
	};
	assert.deepEqual(ld.webPage(C, input), node);
	assert.deepEqual(ld.webPage(C, { ...input, type: 'AboutPage', dateModified: '2026' }), {
		...node,
		'@type': 'AboutPage',
		dateModified: '2026'
	});
	requires((page) => ld.webPage(C, page), input, {
		path: 'webPage path',
		name: 'webPage name',
		description: 'webPage description',
		inLanguage: 'webPage inLanguage'
	});
});

test('softwareApplication', () => {
	const input = { name: 'N', description: 'D', path: '/a', category: 'C', operatingSystem: 'OS' };
	const node = {
		'@type': 'SoftwareApplication',
		name: 'N',
		description: 'D',
		url: 'https://seo.test/a',
		applicationCategory: 'C',
		operatingSystem: 'OS',
		license: LICENSE,
		isAccessibleForFree: true,
		offers: { '@type': 'Offer', price: '0', priceCurrency: 'EUR' },
		author: AUTHOR,
		publisher: ORG
	};
	assert.deepEqual(ld.softwareApplication(C, input), node);
	const features = ['f'];
	const full = ld.softwareApplication(C, {
		...input,
		type: 'WebApplication',
		version: '1',
		downloadUrl: 'https://d.test',
		screenshot: '/s.png',
		featureList: features
	});
	assert.deepEqual(full, {
		...node,
		'@type': 'WebApplication',
		softwareVersion: '1',
		downloadUrl: 'https://d.test',
		screenshot: 'https://seo.test/s.png',
		featureList: ['f']
	});
	assert.notEqual(full.featureList, features);
	requires((app) => ld.softwareApplication(C, app), input, {
		name: 'softwareApplication name',
		description: 'softwareApplication description',
		path: 'softwareApplication path',
		category: 'softwareApplication category',
		operatingSystem: 'softwareApplication operatingSystem'
	});
});

test('softwareSourceCode and breadcrumbList', () => {
	const input = { name: 'N', description: 'D', programmingLanguage: ['Lua'] };
	const node = ld.softwareSourceCode(C, input);
	assert.deepEqual(node, {
		'@type': 'SoftwareSourceCode',
		name: 'N',
		description: 'D',
		codeRepository: 'https://forge.test/acme',
		programmingLanguage: ['Lua'],
		license: LICENSE,
		author: AUTHOR
	});
	assert.notEqual(node.programmingLanguage, input.programmingLanguage);
	requires((code) => ld.softwareSourceCode(C, code), input, {
		name: 'softwareSourceCode name',
		description: 'softwareSourceCode description',
		programmingLanguage: 'softwareSourceCode programmingLanguage'
	});
	assert.deepEqual(
		ld.breadcrumbList(C, [
			{ name: 'H', path: '/' },
			{ name: 'A', path: '/a' }
		]),
		{
			'@type': 'BreadcrumbList',
			itemListElement: [
				{ '@type': 'ListItem', position: 1, name: 'H', item: 'https://seo.test/' },
				{ '@type': 'ListItem', position: 2, name: 'A', item: 'https://seo.test/a' }
			]
		}
	);
	assert.throws(() => ld.breadcrumbList(C, []), {
		message: 'site-seo JSON-LD: breadcrumbList crumbs is required'
	});
	requires(
		(crumb) => ld.breadcrumbList(C, [crumb]),
		{ name: 'H', path: '/' },
		{
			name: 'breadcrumb name',
			path: 'breadcrumb path'
		}
	);
});

test('faqPage and howTo', () => {
	assert.deepEqual(ld.faqPage([{ question: 'Q', answer: 'A' }]), {
		'@type': 'FAQPage',
		mainEntity: [
			{ '@type': 'Question', name: 'Q', acceptedAnswer: { '@type': 'Answer', text: 'A' } }
		]
	});
	assert.throws(() => ld.faqPage([]), { message: 'site-seo JSON-LD: faqPage entries is required' });
	requires(
		(entry) => ld.faqPage([entry]),
		{ question: 'Q', answer: 'A' },
		{
			question: 'FAQ question',
			answer: 'FAQ answer'
		}
	);
	const step = { name: 's', text: 'x' };
	const input = {
		path: '/a',
		name: 'N',
		description: 'D',
		steps: [step, { ...step, anchor: 'two' }]
	};
	const howToStep = { '@type': 'HowToStep', position: 1, name: 's', text: 'x' };
	const node = {
		'@type': 'HowTo',
		name: 'N',
		description: 'D',
		step: [howToStep, { ...howToStep, position: 2, url: 'https://seo.test/a#two' }]
	};
	assert.deepEqual(ld.howTo(C, input), node);
	assert.deepEqual(ld.howTo(C, { ...input, totalTime: 'PT1M' }), { ...node, totalTime: 'PT1M' });
	requires((howTo) => ld.howTo(C, howTo), input, {
		path: 'howTo path',
		name: 'howTo name',
		description: 'howTo description',
		steps: 'howTo steps'
	});
	requires((one) => ld.howTo(C, { ...input, steps: [one] }), step, {
		name: 'howTo step name',
		text: 'howTo step text'
	});
});

test('dataset', () => {
	const description = 'd'.repeat(50);
	const input = { name: 'N', description, path: '/d', dateModified: '2026' };
	const node = {
		'@type': 'Dataset',
		name: 'N',
		description,
		url: 'https://seo.test/d',
		dateModified: '2026',
		license: LICENSE,
		isAccessibleForFree: true,
		creator: AUTHOR
	};
	assert.deepEqual(ld.dataset(C, input), node);
	const keywords = ['k'];
	const full = ld.dataset(C, {
		...input,
		keywords,
		distribution: [{ path: '/f.json', encodingFormat: 'application/json' }]
	});
	assert.deepEqual(full, {
		...node,
		keywords: ['k'],
		distribution: [
			{
				'@type': 'DataDownload',
				contentUrl: 'https://seo.test/f.json',
				encodingFormat: 'application/json'
			}
		]
	});
	assert.notEqual(full.keywords, keywords);
	assert.throws(() => ld.dataset(C, { ...input, description: 'd'.repeat(49) }), {
		message: 'site-seo JSON-LD: dataset description needs 50 characters or more'
	});
	requires((dataset) => ld.dataset(C, dataset), input, {
		name: 'dataset name',
		description: 'dataset description',
		path: 'dataset path',
		dateModified: 'dataset dateModified'
	});
	requires(
		(file) => ld.dataset(C, { ...input, distribution: [file] }),
		{ path: '/f', encodingFormat: 'x' },
		{
			encodingFormat: 'dataset distribution encodingFormat'
		}
	);
});

test('definedTermSet', () => {
	const term = { id: 'sfb', name: 'SFB', description: 'D' };
	const url = 'https://seo.test/g';
	const defined = {
		'@type': 'DefinedTerm',
		'@id': `${url}#sfb`,
		name: 'SFB',
		description: 'D',
		url: `${url}#sfb`,
		inDefinedTermSet: { '@id': `${url}#terms` }
	};
	const input = { path: '/g', name: 'G', terms: [term] };
	const node = {
		'@type': 'DefinedTermSet',
		'@id': `${url}#terms`,
		name: 'G',
		url,
		hasDefinedTerm: [defined]
	};
	assert.deepEqual(ld.definedTermSet(C, input), node);
	assert.deepEqual(ld.definedTermSet(C, { ...input, terms: [{ ...term, aliases: [] }] }), node);
	const aliases = ['s'];
	const aliased = ld.definedTermSet(C, { ...input, terms: [{ ...term, aliases }] });
	assert.deepEqual(aliased.hasDefinedTerm, [{ ...defined, alternateName: ['s'] }]);
	assert.notEqual(aliased.hasDefinedTerm[0].alternateName, aliases);
	requires((set) => ld.definedTermSet(C, set), input, {
		path: 'definedTermSet path',
		name: 'definedTermSet name',
		terms: 'definedTermSet terms'
	});
	requires((one) => ld.definedTermSet(C, { ...input, terms: [one] }), term, {
		id: 'term id',
		name: 'term name',
		description: 'term description'
	});
});

test('article', () => {
	const headline = 'h'.repeat(110);
	const input = {
		path: '/p',
		headline,
		description: 'D',
		inLanguage: 'en',
		dateModified: '2026'
	};
	const url = 'https://seo.test/p';
	const node = {
		'@type': 'Article',
		'@id': `${url}#article`,
		headline,
		description: 'D',
		url,
		mainEntityOfPage: { '@id': `${url}#webpage` },
		inLanguage: 'en',
		dateModified: '2026',
		author: AUTHOR,
		publisher: ORG
	};
	assert.deepEqual(ld.article(C, input), node);
	assert.deepEqual(ld.article(C, { ...input, keywords: [], sources: [] }), node);
	const keywords = ['k'];
	const sources = ['https://s.test'];
	const full = ld.article(C, {
		...input,
		type: 'TechArticle',
		datePublished: '2025',
		keywords,
		sources,
		image: '/i.png'
	});
	assert.deepEqual(full, {
		...node,
		'@type': 'TechArticle',
		datePublished: '2025',
		keywords: ['k'],
		citation: ['https://s.test'],
		image: 'https://seo.test/i.png'
	});
	assert.notEqual(full.keywords, keywords);
	assert.notEqual(full.citation, sources);
	assert.throws(() => ld.article(C, { ...input, headline: 'h'.repeat(111) }), {
		message: 'site-seo JSON-LD: article headline must be 110 characters or fewer'
	});
	requires((article) => ld.article(C, article), input, {
		path: 'article path',
		headline: 'article headline',
		description: 'article description',
		inLanguage: 'article inLanguage',
		dateModified: 'article dateModified'
	});
});

test('graph and serializeJsonLd', () => {
	assert.deepEqual(ld.graph([1]), { '@context': 'https://schema.org', '@graph': [1] });
	assert.throws(() => ld.graph([]), { message: 'site-seo JSON-LD: graph nodes is required' });
	assert.equal(
		ld.serializeJsonLd({ a: '<<\u2028\u2028\u2029\u2029>' }),
		'{"a":"\\u003c\\u003c\\u2028\\u2028\\u2029\\u2029>"}'
	);
});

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
	const required = {
		SoftwareApplication: ['name', 'applicationCategory', 'operatingSystem', 'offers'],
		WebApplication: ['name', 'applicationCategory', 'operatingSystem', 'offers'],
		SoftwareSourceCode: ['name', 'codeRepository'],
		FAQPage: ['mainEntity'],
		Question: ['name', 'acceptedAnswer'],
		Answer: ['text'],
		HowTo: ['name', 'step'],
		HowToStep: ['text'],
		BreadcrumbList: ['itemListElement'],
		ListItem: ['position', 'name'],
		Organization: ['name', 'url'],
		Person: ['name'],
		WebSite: ['name', 'url'],
		Dataset: ['name', 'description'],
		Article: ['headline', 'author', 'dateModified'],
		TechArticle: ['headline', 'author', 'dateModified'],
		BlogPosting: ['headline', 'author', 'dateModified'],
		DefinedTermSet: ['name', 'hasDefinedTerm'],
		DefinedTerm: ['name', 'description'],
		Offer: ['price', 'priceCurrency']
	};
	for (const [type, properties] of Object.entries(required)) {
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
