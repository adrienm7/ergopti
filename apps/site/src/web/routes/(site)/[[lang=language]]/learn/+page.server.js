// apps/site/src/web/routes/(site)/[[lang=language]]/learn/+page.server.js

import { pageHead } from '#lib/server/head.server.js';
import { learnDocuments } from '#lib/server/documents.server.js';
import { bySubject, slugs } from '#lib/server/learn.server.js';
import { translator } from '#lib/i18n/index.js';
import { DEFAULT_LANGUAGE } from '#lib/i18n/languages.js';
import { ROUTES } from '#lib/navigation.js';

/** The Learn section's front page: every article, by subject. */
export function load({ params }) {
	const language = params.lang ?? DEFAULT_LANGUAGE;
	const { t } = translator(language);
	return {
		head: pageHead({
			language,
			path: ROUTES.learn,
			title: t('learn.title'),
			description: t('learn.description')
		}),
		subjects: bySubject(language, 'articles'),
		layouts: slugs(language, 'layouts').length,
		terms: slugs(language, 'glossary').length,
		documents: learnDocuments()
	};
}
