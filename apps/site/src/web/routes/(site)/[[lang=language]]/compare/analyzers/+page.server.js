// apps/site/src/web/routes/(site)/[[lang=language]]/compare/analyzers/+page.server.js

import { familyTools } from '#lib/server/catalogue.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';

/** What the table compares, in order. */
const FEATURES = [
	'in_browser',
	'own_text',
	'french_text',
	'dead_keys',
	'modifier_cost',
	'layout_editing',
	'tunable_weights',
	'single_score',
	'share_link'
];

/** The tools that measure a layout. */
export function load({ params }) {
	const { t } = translator(params.lang);
	return {
		head: pageHead({
			path: ROUTES.compareAnalyzers,
			language: params.lang,
			title: t('compare.analyzers.title'),
			description: t('compare.analyzers.description')
		}),
		features: FEATURES,
		tools: familyTools(params.lang, 'analyzer', FEATURES),
		more: [
			{ href: ROUTES.compareOptimizers, words: t('compare.analyzers.next') },
			{ href: ROUTES.scoring, words: t('compare.layouts.how') }
		]
	};
}
