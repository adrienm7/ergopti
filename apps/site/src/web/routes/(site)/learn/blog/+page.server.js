// apps/site/src/web/routes/(site)/learn/blog/+page.server.js

import { pageHead } from '#lib/server/head.server.js';
import { posts } from '#lib/server/learn.server.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';

const { t } = translator();

/** Every post, newest first. */
export function load() {
	return {
		head: pageHead({
			path: ROUTES.blog,
			title: t('learn.blog_title'),
			description: t('learn.blog_description')
		}),
		posts: posts()
	};
}
