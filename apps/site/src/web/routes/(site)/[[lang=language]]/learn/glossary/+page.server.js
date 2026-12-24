// apps/site/src/web/routes/(site)/[[lang=language]]/learn/glossary/+page.server.js

import { pageHead } from '#lib/server/head.server.js';
import { card, glossarySet, slugs } from '#lib/server/learn.server.js';
import { glossaryJsonld } from '#lib/server/reading.server.js';
import { DEFAULT_LANGUAGE } from '#lib/i18n/languages.js';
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
export function load({ params }) {
	const language = params.lang ?? DEFAULT_LANGUAGE;
	const { name, description } = glossarySet(language);
	const terms = slugs(language, 'glossary')
		.map((slug) => card(language, 'glossary', slug))
		.sort((a, b) => a.title.localeCompare(b.title, language));
	const unknown = terms.find((term) => !CATEGORIES.includes(term.category));
	if (unknown) throw new Error(`glossary: ${unknown.title} is in no listed category`);
	return {
		head: pageHead({
			language,
			path: ROUTES.glossary,
			title: name,
			description,
			jsonld: [glossaryJsonld(language, terms)]
		}),
		groups: CATEGORIES.map((id) => ({ id, terms: terms.filter((term) => term.category === id) }))
	};
}
