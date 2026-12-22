// apps/site/src/web/routes/(site)/compare/trainers/+page.server.js

import catalogue from '../../../../content/data/catalog/typing_trainers.json';
import { catalogueEntries } from '#lib/server/catalogue.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';

const { t } = translator();

/** The trainers of the catalogue. */
export function load() {
	const entries = catalogueEntries('typing_trainers', catalogue.trainers, catalogue.retrieved);
	return {
		head: pageHead({
			path: ROUTES.compareTrainers,
			title: t('compare.trainers.title'),
			description: t('compare.trainers.description')
		}),
		features: Object.keys(entries[0].features),
		entries
	};
}
