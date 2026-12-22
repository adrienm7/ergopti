// apps/site/src/web/routes/(site)/compare/+page.server.js

import facts from '../../../content/data/catalog/layouts_facts.json';
import { catalogueEntries } from '#lib/server/catalogue.server.js';
import { metricTable, ranking } from '#lib/server/data.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';

const { t } = translator();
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
export function load() {
	return {
		head: pageHead({
			path: ROUTES.compare,
			title: t('compare.layouts.title'),
			description: t('compare.layouts.description')
		}),
		tables: CORPORA.map((corpus) => {
			const table = metricTable(corpus, METRICS);
			return {
				...table,
				ranking: ranking(
					corpus,
					table.rows.map((row) => row.id)
				)
			};
		}),
		entries: catalogueEntries('layouts_facts', facts.layouts, facts.retrieved)
	};
}
