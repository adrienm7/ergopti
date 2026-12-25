// apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/statistics/+page.server.js

import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';
import { pageHead } from '#lib/server/head.server.js';

/** What the app measures, in words: the live windows load their own data. */
export function load({ params }) {
	const { t } = translator(params.lang);
	return {
		head: pageHead({
			language: params.lang,
			path: ROUTES.statistics,
			title: t('statistics.title'),
			description: t('statistics.description')
		})
	};
}
