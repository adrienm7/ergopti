// apps/site/src/web/routes/(site)/learn/+page.server.js

import { pageHead } from '#lib/server/head.server.js';
import { card, posts, slugs } from '#lib/server/learn.server.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';

const { t } = translator();
const RECENT = 6;

/** The Learn section's front page. */
export function load() {
	return {
		head: pageHead({
			path: ROUTES.learn,
			title: t('learn.title'),
			description: t('learn.description')
		}),
		articles: slugs('articles').map((slug) => card('articles', slug)),
		posts: posts().slice(0, RECENT),
		terms: slugs('glossary').length
	};
}
