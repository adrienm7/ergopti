// apps/site/src/web/routes/(site)/[[lang=language]]/search/+page.server.js

import { pageHead } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';

/** The search page's head; its results come from the index in the browser. */
export function load({ params }) {
	const { t } = translator(params.lang);
	return {
		head: pageHead({
			language: params.lang,
			path: ROUTES.search,
			title: t('search.title'),
			description: t('search.description')
		})
	};
}
