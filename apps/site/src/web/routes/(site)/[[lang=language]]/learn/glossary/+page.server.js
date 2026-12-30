// apps/site/src/web/routes/(site)/[[lang=language]]/learn/glossary/+page.server.js

import { pageHead } from '#lib/server/head.server.js';
import { bySubject, glossarySet } from '#lib/server/learn.server.js';
import { glossaryJsonld } from '#lib/server/reading.server.js';
import { DEFAULT_LANGUAGE } from '#lib/i18n/languages.js';
import { ROUTES } from '#lib/navigation.js';

/** The glossary, by subject then by name. */
export function load({ params }) {
	const language = params.lang ?? DEFAULT_LANGUAGE;
	const { name, description } = glossarySet(language);
	const groups = bySubject(language, 'glossary');
	const terms = groups
		.flatMap(({ pages }) => pages)
		.sort((a, b) => a.title.localeCompare(b.title, language));
	return {
		head: pageHead({
			language,
			path: ROUTES.glossary,
			title: name,
			description,
			jsonld: [glossaryJsonld(language, terms)]
		}),
		groups
	};
}
