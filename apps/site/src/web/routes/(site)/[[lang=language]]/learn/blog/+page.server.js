// apps/site/src/web/routes/(site)/[[lang=language]]/learn/blog/+page.server.js

import { pageHead } from '#lib/server/head.server.js';
import { posts } from '#lib/server/learn.server.js';
import { translator } from '#lib/i18n/index.js';
import { DEFAULT_LANGUAGE } from '#lib/i18n/languages.js';
import { ROUTES } from '#lib/navigation.js';

/** Every post, newest first. */
export function load({ params }) {
	const language = params.lang ?? DEFAULT_LANGUAGE;
	const { t } = translator(language);
	return {
		head: pageHead({
			language,
			path: ROUTES.blog,
			title: t('learn.blog_title'),
			description: t('learn.blog_description')
		}),
		posts: posts(language)
	};
}
