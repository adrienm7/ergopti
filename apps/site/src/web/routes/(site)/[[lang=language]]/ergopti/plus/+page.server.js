// apps/site/src/web/routes/(site)/[[lang=language]]/ergopti/plus/+page.server.js

import { DEFAULT_LANGUAGE } from '#lib/i18n/languages.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';
import { plusGroups } from '#lib/server/layout-extras.server.js';
import { pageHead } from '#lib/server/head.server.js';

/** What the app adds on this layout, group by group. */
export function load({ params }) {
	const { t } = translator(params.lang);
	return {
		head: pageHead({
			language: params.lang,
			path: ROUTES.layoutPlus,
			title: t('plus.title'),
			description: t('plus.description')
		}),
		groups: plusGroups(params.lang ?? DEFAULT_LANGUAGE)
	};
}
