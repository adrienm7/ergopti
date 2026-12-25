// apps/site/src/web/routes/(site)/docs/+page.server.js

import { docsIndex } from '#lib/server/docs.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';

/** The recipes, the apps and the packages. */
export function load() {
	const { t } = translator();
	return {
		head: pageHead({
			path: ROUTES.docs,
			title: t('docs.title'),
			description: t('docs.description')
		}),
		groups: Object.entries(docsIndex()).map(([id, entries]) => ({ id, entries }))
	};
}
