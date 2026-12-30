// apps/site/src/web/routes/(site)/[[lang=language]]/ergopti/history/+page.server.js

import { DEFAULT_LANGUAGE } from '#lib/i18n/languages.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';
import { pageHead } from '#lib/server/head.server.js';
import { layoutHistory } from '#lib/server/layout_history.server.js';

/** Every version that led to the layout, step by step. */
export async function load({ params }) {
	const { t } = translator(params.lang);
	return {
		head: pageHead({
			language: params.lang,
			path: ROUTES.layoutHistory,
			title: t('history.title'),
			description: t('history.description')
		}),
		...(await layoutHistory(params.lang ?? DEFAULT_LANGUAGE))
	};
}
