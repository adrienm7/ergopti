// apps/site/src/web/routes/(site)/learn/glossary/+page.server.js

import { pageHead } from '#lib/server/head.server.js';
import { card, glossarySet, slugs } from '#lib/server/learn.server.js';
import { glossaryJsonld } from '#lib/server/reading.server.js';
import { ROUTES } from '#lib/navigation.js';

const CATEGORIES = [
	'layouts',
	'metrics',
	'typing',
	'ergonomics',
	'text-expansion',
	'input',
	'hardware',
	'operating-systems'
];

/** The glossary, by category then by name. */
export function load() {
	const terms = slugs('glossary')
		.map((slug) => card('glossary', slug))
		.sort((a, b) => a.title.localeCompare(b.title, 'en'));
	const unknown = terms.find((term) => !CATEGORIES.includes(term.category));
	if (unknown) throw new Error(`glossary: ${unknown.title} is in no listed category`);
	return {
		head: pageHead({
			path: ROUTES.glossary,
			title: glossarySet.name,
			description: glossarySet.description,
			jsonld: [glossaryJsonld(terms)]
		}),
		groups: CATEGORIES.map((id) => ({ id, terms: terms.filter((term) => term.category === id) }))
	};
}
