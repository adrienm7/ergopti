// tools/site-seo/lib/jsonld.js

/**
 * ==============================================================================
 * MODULE: JSON-LD Builders
 * DESCRIPTION:
 * Builds the schema.org nodes the site publishes (SoftwareApplication,
 * SoftwareSourceCode, FAQPage, HowTo, BreadcrumbList, Organization, Person,
 * WebSite, WebPage, Dataset, DefinedTermSet) and validates any node against
 * the properties search and answer engines require. The same validator runs in
 * the builders and in the post-build gate, so a hand-written block in a page
 * meets the rules a built one does.
 *
 * FEATURES & RATIONALE:
 * 1. Builders throw on a missing required value instead of emitting a node an
 *    engine would ignore silently.
 * 2. Stable `@id`s (`<origin>/#organization`, `<origin>/#website`) let pages
 *    reference the publisher instead of repeating it.
 * 3. `serializeJsonLd` escapes `<` so a value can never close the script tag.
 * ==============================================================================
 */

import { absoluteUrl } from './config.js';

const CONTEXT = 'https://schema.org';

function need(value, what) {
	if (
		value === undefined ||
		value === null ||
		value === '' ||
		(Array.isArray(value) && value.length === 0)
	)
		throw new Error(`site-seo JSON-LD: ${what} is required`);
	return value;
}

/** The stable node id of the publisher. */
export const organizationId = (config) => `${config.origin}/#organization`;
/** The stable node id of the author. */
export const personId = (config) => `${config.origin}/#author`;
/** The stable node id of the web site. */
export const websiteId = (config) => `${config.origin}/#website`;

/**
 * The publishing organization.
 * @param {Readonly<object>} config The validated configuration.
 * @returns {object} An Organization node.
 */
export function organization(config) {
	return {
		'@type': 'Organization',
		'@id': organizationId(config),
		name: config.organization.name,
		url: config.organization.url,
		logo: absoluteUrl(config, config.organization.logo),
		sameAs: [...config.organization.same_as],
		founder: { '@id': personId(config) }
	};
}

/**
 * The author.
 * @param {Readonly<object>} config The validated configuration.
 * @returns {object} A Person node.
 */
export function person(config) {
	return {
		'@type': 'Person',
		'@id': personId(config),
		name: config.author.name,
		url: config.author.url,
		sameAs: [...config.author.same_as]
	};
}

/**
 * The web site, in the given language.
 * @param {Readonly<object>} config The validated configuration.
 * @param {{inLanguage?: string}} [options] BCP-47 language of the site version.
 * @returns {object} A WebSite node.
 */
export function website(config, { inLanguage = config.default_locale } = {}) {
	return {
		'@type': 'WebSite',
		'@id': websiteId(config),
		name: config.site_name,
		url: `${config.origin}/`,
		description: config.summary,
		inLanguage,
		publisher: { '@id': organizationId(config) }
	};
}

/**
 * One page.
 * @param {Readonly<object>} config The validated configuration.
 * @param {{path: string, name: string, description: string, inLanguage: string,
 *   dateModified?: string, type?: string}} page The page.
 * @returns {object} A WebPage (or subtype) node.
 */
export function webPage(config, page) {
	const url = absoluteUrl(config, need(page.path, 'webPage path'));
	return {
		'@type': page.type ?? 'WebPage',
		'@id': `${url}#webpage`,
		url,
		name: need(page.name, 'webPage name'),
		description: need(page.description, 'webPage description'),
		inLanguage: need(page.inLanguage, 'webPage inLanguage'),
		isPartOf: { '@id': websiteId(config) },
		...(page.dateModified ? { dateModified: page.dateModified } : {}),
		author: { '@id': personId(config) },
		publisher: { '@id': organizationId(config) }
	};
}

/**
 * A software application (the layout, the app or the Lab).
 * @param {Readonly<object>} config The validated configuration.
 * @param {{name: string, description: string, path: string, category: string,
 *   operatingSystem: string, version?: string, downloadUrl?: string,
 *   screenshot?: string, featureList?: string[], type?: string}} app The application.
 * @returns {object} A SoftwareApplication (or WebApplication) node.
 */
export function softwareApplication(config, app) {
	return {
		'@type': app.type ?? 'SoftwareApplication',
		name: need(app.name, 'softwareApplication name'),
		description: need(app.description, 'softwareApplication description'),
		url: absoluteUrl(config, need(app.path, 'softwareApplication path')),
		applicationCategory: need(app.category, 'softwareApplication category'),
		operatingSystem: need(app.operatingSystem, 'softwareApplication operatingSystem'),
		...(app.version ? { softwareVersion: app.version } : {}),
		...(app.downloadUrl ? { downloadUrl: app.downloadUrl } : {}),
		...(app.screenshot ? { screenshot: absoluteUrl(config, app.screenshot) } : {}),
		...(app.featureList ? { featureList: [...app.featureList] } : {}),
		license: config.license_url,
		isAccessibleForFree: true,
		offers: { '@type': 'Offer', price: '0', priceCurrency: 'EUR' },
		author: { '@id': personId(config) },
		publisher: { '@id': organizationId(config) }
	};
}

/**
 * The source repository.
 * @param {Readonly<object>} config The validated configuration.
 * @param {{name: string, description: string, programmingLanguage: string[]}} code The code.
 * @returns {object} A SoftwareSourceCode node.
 */
export function softwareSourceCode(config, code) {
	return {
		'@type': 'SoftwareSourceCode',
		name: need(code.name, 'softwareSourceCode name'),
		description: need(code.description, 'softwareSourceCode description'),
		codeRepository: config.repository,
		programmingLanguage: [
			...need(code.programmingLanguage, 'softwareSourceCode programmingLanguage')
		],
		license: config.license_url,
		author: { '@id': personId(config) }
	};
}

/**
 * A breadcrumb trail.
 * @param {Readonly<object>} config The validated configuration.
 * @param {Array<{name: string, path: string}>} crumbs From the home page to the current page.
 * @returns {object} A BreadcrumbList node.
 */
export function breadcrumbList(config, crumbs) {
	need(crumbs, 'breadcrumbList crumbs');
	return {
		'@type': 'BreadcrumbList',
		itemListElement: crumbs.map((crumb, index) => ({
			'@type': 'ListItem',
			position: index + 1,
			name: need(crumb.name, 'breadcrumb name'),
			item: absoluteUrl(config, need(crumb.path, 'breadcrumb path'))
		}))
	};
}

/**
 * A FAQ; every question must be visible on the page (the gate checks it).
 * @param {Array<{question: string, answer: string}>} entries Questions and plain-text answers.
 * @returns {object} A FAQPage node.
 */
export function faqPage(entries) {
	need(entries, 'faqPage entries');
	return {
		'@type': 'FAQPage',
		mainEntity: entries.map((entry) => ({
			'@type': 'Question',
			name: need(entry.question, 'FAQ question'),
			acceptedAnswer: { '@type': 'Answer', text: need(entry.answer, 'FAQ answer') }
		}))
	};
}

/**
 * A procedure whose steps are the page's visible ordered list.
 * @param {{name: string, description: string, totalTime?: string,
 *   steps: Array<{name: string, text: string, anchor?: string}>, path: string}} howTo The procedure.
 * @param {Readonly<object>} config The validated configuration.
 * @returns {object} A HowTo node.
 */
export function howTo(config, howTo) {
	const url = absoluteUrl(config, need(howTo.path, 'howTo path'));
	return {
		'@type': 'HowTo',
		name: need(howTo.name, 'howTo name'),
		description: need(howTo.description, 'howTo description'),
		...(howTo.totalTime ? { totalTime: howTo.totalTime } : {}),
		step: need(howTo.steps, 'howTo steps').map((step, index) => ({
			'@type': 'HowToStep',
			position: index + 1,
			name: need(step.name, 'howTo step name'),
			text: need(step.text, 'howTo step text'),
			...(step.anchor ? { url: `${url}#${step.anchor}` } : {})
		}))
	};
}

/**
 * A published dataset (benchmarks, corpus statistics).
 * @param {Readonly<object>} config The validated configuration.
 * @param {{name: string, description: string, path: string, dateModified: string,
 *   keywords?: string[], distribution?: Array<{path: string, encodingFormat: string}>}} dataset The dataset.
 * @returns {object} A Dataset node.
 */
export function dataset(config, dataset) {
	const description = need(dataset.description, 'dataset description');
	if (description.length < 50)
		throw new Error('site-seo JSON-LD: dataset description needs 50 characters or more');
	return {
		'@type': 'Dataset',
		name: need(dataset.name, 'dataset name'),
		description,
		url: absoluteUrl(config, need(dataset.path, 'dataset path')),
		dateModified: need(dataset.dateModified, 'dataset dateModified'),
		license: config.license_url,
		isAccessibleForFree: true,
		creator: { '@id': personId(config) },
		...(dataset.keywords ? { keywords: [...dataset.keywords] } : {}),
		...(dataset.distribution
			? {
					distribution: dataset.distribution.map((file) => ({
						'@type': 'DataDownload',
						contentUrl: absoluteUrl(config, file.path),
						encodingFormat: need(file.encodingFormat, 'dataset distribution encodingFormat')
					}))
				}
			: {})
	};
}

/**
 * A glossary; each term's url is its anchor on the glossary page.
 * @param {Readonly<object>} config The validated configuration.
 * @param {{name: string, path: string, terms: Array<{id: string, name: string, description: string,
 *   aliases?: string[]}>}} glossary The glossary; a term's aliases become its alternateName.
 * @returns {object} A DefinedTermSet node.
 */
export function definedTermSet(config, glossary) {
	const url = absoluteUrl(config, need(glossary.path, 'definedTermSet path'));
	return {
		'@type': 'DefinedTermSet',
		'@id': `${url}#terms`,
		name: need(glossary.name, 'definedTermSet name'),
		url,
		hasDefinedTerm: need(glossary.terms, 'definedTermSet terms').map((term) => ({
			'@type': 'DefinedTerm',
			'@id': `${url}#${need(term.id, 'term id')}`,
			name: need(term.name, 'term name'),
			description: need(term.description, 'term description'),
			...(term.aliases?.length ? { alternateName: [...term.aliases] } : {}),
			url: `${url}#${term.id}`,
			inDefinedTermSet: { '@id': `${url}#terms` }
		}))
	};
}

/**
 * An article (a Learn page or a guide). It carries no date: schema.org and the search
 * engines ask for none, and the site shows none.
 * @param {Readonly<object>} config The validated configuration.
 * @param {{type?: 'Article' | 'TechArticle', path: string, headline: string,
 *   description: string, inLanguage: string,
 *   keywords?: string[], sources?: string[], image?: string}} article The article; its
 *   sources (URLs it cites) become `citation`.
 * @returns {object} An Article node.
 */
export function article(config, article) {
	const url = absoluteUrl(config, need(article.path, 'article path'));
	const headline = need(article.headline, 'article headline');
	if (headline.length > 110)
		throw new Error('site-seo JSON-LD: article headline must be 110 characters or fewer');
	return {
		'@type': article.type ?? 'Article',
		'@id': `${url}#article`,
		headline,
		description: need(article.description, 'article description'),
		url,
		mainEntityOfPage: { '@id': `${url}#webpage` },
		inLanguage: need(article.inLanguage, 'article inLanguage'),
		...(article.keywords?.length ? { keywords: [...article.keywords] } : {}),
		...(article.sources?.length ? { citation: [...article.sources] } : {}),
		...(article.image ? { image: absoluteUrl(config, article.image) } : {}),
		author: { '@id': personId(config) },
		publisher: { '@id': organizationId(config) }
	};
}

/**
 * Wraps nodes in one document with a shared context.
 * @param {Array<object>} nodes schema.org nodes without @context.
 * @returns {object} A JSON-LD document with an @graph.
 */
export function graph(nodes) {
	return { '@context': CONTEXT, '@graph': need(nodes, 'graph nodes') };
}

/**
 * Serialises a JSON-LD document for a `<script type="application/ld+json">`.
 * @param {object} document The JSON-LD document.
 * @returns {string} JSON safe to embed in HTML.
 */
export function serializeJsonLd(document) {
	return JSON.stringify(document)
		.replace(/</g, '\\u003c')
		.replace(/\u2028/g, '\\u2028')
		.replace(/\u2029/g, '\\u2029');
}

// Required properties per type: what Google, Bing and the schema.org
// validator need before a node counts. Nested types are checked where they
// appear.
const REQUIRED = {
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
	Article: ['headline', 'author'],
	TechArticle: ['headline', 'author'],
	DefinedTermSet: ['name', 'hasDefinedTerm'],
	DefinedTerm: ['name', 'description'],
	Offer: ['price', 'priceCurrency']
};

/** The types of a text of the site, and what may not be said of one (maintainer, 2026-12-29). */
const UNDATED = new Set(['Article', 'TechArticle', 'BlogPosting', 'NewsArticle']);
const DATES = ['datePublished', 'dateModified', 'dateCreated'];

/**
 * Validates a parsed JSON-LD document.
 * @param {unknown} document A parsed `application/ld+json` value.
 * @returns {string[]} Problems found; empty when the document is valid.
 */
export function validateJsonLd(document) {
	const problems = [];
	const roots = Array.isArray(document) ? document : [document];
	for (const root of roots) {
		if (!root || typeof root !== 'object') {
			problems.push('a JSON-LD root is not an object');
			continue;
		}
		const context = root['@context'];
		if (typeof context !== 'string' || !/^https?:\/\/schema\.org\/?$/.test(context))
			problems.push('@context must be https://schema.org');
		const nodes = Array.isArray(root['@graph']) ? root['@graph'] : [root];
		for (const node of nodes) visit(node, '$', problems, true);
	}
	return problems;
}

function visit(node, where, problems, topLevel) {
	if (Array.isArray(node)) {
		node.forEach((child, index) => visit(child, `${where}[${index}]`, problems, false));
		return;
	}
	if (!node || typeof node !== 'object') return;
	const type = node['@type'];
	if (topLevel && !type) problems.push(`${where}: node has no @type`);
	if (UNDATED.has(type))
		for (const property of DATES)
			if (property in node) problems.push(`${where} (${type}): ${property} dates an article`);
	if (typeof type === 'string' && REQUIRED[type]) {
		for (const property of REQUIRED[type]) {
			const value = node[property];
			if (
				value === undefined ||
				value === null ||
				value === '' ||
				(Array.isArray(value) && value.length === 0)
			)
				problems.push(`${where} (${type}): missing ${property}`);
		}
	}
	if (type === 'BreadcrumbList' && Array.isArray(node.itemListElement)) {
		node.itemListElement.forEach((item, index) => {
			if (item?.position !== index + 1)
				problems.push(`${where} (BreadcrumbList): position ${index + 1} is out of order`);
			if (index < node.itemListElement.length - 1 && !item?.item)
				problems.push(`${where} (BreadcrumbList): item ${index + 1} has no URL`);
		});
	}
	for (const [key, value] of Object.entries(node))
		if (key !== '@context') visit(value, `${where}.${key}`, problems, false);
}

/**
 * Every FAQ question of a validated document, for the visibility check.
 * @param {unknown} document A parsed JSON-LD document.
 * @returns {string[]} The question names.
 */
export function faqQuestions(document) {
	const out = [];
	const walk = (node) => {
		if (Array.isArray(node)) node.forEach(walk);
		else if (node && typeof node === 'object') {
			if (node['@type'] === 'Question' && typeof node.name === 'string') out.push(node.name);
			Object.values(node).forEach(walk);
		}
	};
	walk(document);
	return out;
}

/**
 * Whether a document says its page is an article.
 * @param {unknown} document A parsed JSON-LD document.
 * @returns {boolean} True when it is one, or holds one in its graph.
 */
export const isArticle = (document) =>
	[document, ...(document?.['@graph'] ?? [])].some((node) => UNDATED.has(node?.['@type']));
