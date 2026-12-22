// apps/site/src/web/routes/(site)/compare/apps/+page.server.js

import catalogue from '../../../../content/data/catalog/software_alternatives.json';
import { catalogueEntries } from '#lib/server/catalogue.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';

const { t } = translator();

/** The apps of the catalogue. */
export function load() {
	const entries = catalogueEntries(
		'software_alternatives',
		catalogue.products,
		catalogue.retrieved
	);
	return {
		head: pageHead({
			path: ROUTES.compareApps,
			title: t('compare.apps.title'),
			description: t('compare.apps.description')
		}),
		features: Object.keys(entries[0].features),
		entries
	};
}
