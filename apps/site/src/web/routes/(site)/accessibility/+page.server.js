// apps/site/src/web/routes/(site)/accessibility/+page.server.js

import { pageHead } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';

const { t } = translator();

/** The statement's head; its text is in the catalogue. */
export function load() {
	return {
		head: pageHead({
			path: ROUTES.accessibility,
			title: t('accessibility.title'),
			description: t('accessibility.description')
		})
	};
}
