// apps/site/src/web/routes/(site)/[[lang=language]]/compare/optimizers/+page.server.js

import { familyTools } from '#lib/server/catalogue.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';

/** What the table compares, in order. */
const FEATURES = [
	'in_browser',
	'desktop_app',
	'french_text',
	'layers',
	'pinned_keys',
	'tunable_weights'
];

/** The tools that search for a layout. */
export function load({ params }) {
	const { t } = translator(params.lang);
	return {
		head: pageHead({
			path: ROUTES.compareOptimizers,
			language: params.lang,
			title: t('compare.optimizers.title'),
			description: t('compare.optimizers.description')
		}),
		features: FEATURES,
		tools: familyTools(params.lang, 'optimizer', FEATURES),
		more: [{ href: ROUTES.compareAnalyzers, words: t('compare.optimizers.next') }]
	};
}
