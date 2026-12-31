// apps/site/src/web/routes/(site)/[[lang=language]]/compare/trainers/+page.server.js

import { catalogueEntries, ourEntry } from '#lib/server/catalogue.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';

/** What the table compares, in order. */
const FEATURES = [
	'custom_layouts',
	'french_language',
	'adaptive_lessons',
	'ngram_drills',
	'offline',
	'statistics_history',
	'accounts_required',
	'ads',
	'multiplayer',
	'open_source'
];

/** The trainers of the catalogue. */
export function load({ params }) {
	const { t } = translator(params.lang);
	return {
		head: pageHead({
			language: params.lang,
			path: ROUTES.compareTrainers,
			title: t('compare.trainers.title'),
			description: t('compare.trainers.description')
		}),
		features: FEATURES,
		ours: ourEntry(params.lang, 'ergotype', FEATURES),
		entries: catalogueEntries(params.lang, ['typing-trainer'], FEATURES)
	};
}
