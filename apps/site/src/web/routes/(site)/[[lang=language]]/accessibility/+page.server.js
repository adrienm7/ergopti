// apps/site/src/web/routes/(site)/[[lang=language]]/accessibility/+page.server.js

import { pageHead } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';

/** The statement's head; its text is in the catalogue. */
export function load({ params }) {
	const { t } = translator(params.lang);
	return {
		head: pageHead({
			language: params.lang,
			path: ROUTES.accessibility,
			title: t('accessibility.title'),
			description: t('accessibility.description')
		})
	};
}
