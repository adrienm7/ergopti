// apps/site/src/web/routes/(site)/[[lang=language]]/learn/+page.server.js

import { pageHead } from '#lib/server/head.server.js';
import { card, posts, slugs } from '#lib/server/learn.server.js';
import { translator } from '#lib/i18n/index.js';
import { DEFAULT_LANGUAGE } from '#lib/i18n/languages.js';
import { ROUTES } from '#lib/navigation.js';

const RECENT = 6;

/** The Learn section's front page. */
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
		articles: slugs(language, 'articles').map((slug) => card(language, 'articles', slug)),
		posts: posts(language).slice(0, RECENT),
		layouts: slugs(language, 'layouts').length,
		terms: slugs(language, 'glossary').length
	};
}
