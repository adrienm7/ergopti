// apps/site/src/web/routes/(site)/[[lang=language]]/compare/+page.server.js

import { catalogueEntries } from '#lib/server/catalogue.server.js';
import { metricTable, ranking } from '#lib/server/data.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { pairLinks } from '#lib/server/pairs.server.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';

const CORPORA = ['fr_wikipedia_1m', 'en_wikipedia_1m'];
const METRICS = [
	'sfb',
	'sfs',
	'lsb',
	'scissors',
	'redirect',
	'roll_in',
	'alternation',
	'home_row',
	'pinky_load',
	'distance'
];

/** The measured layouts and the sourced facts about them. */
export function load({ params }) {
	const { t } = translator(params.lang);
	return {
		head: pageHead({
			language: params.lang,
			path: ROUTES.compare,
			title: t('compare.layouts.title'),
			description: t('compare.layouts.description')
		}),
		tables: CORPORA.map((corpus) => {
			const table = metricTable(params.lang, corpus, METRICS);
			return {
				...table,
				ranking: ranking(
					corpus,
					table.rows.map((row) => row.id),
					params.lang
				)
			};
		}),
		pairs: pairLinks(params.lang),
		entries: catalogueEntries(params.lang, ['layout'])
	};
}
