// apps/site/src/web/routes/(site)/[[lang=language]]/compare/text-expanders/+page.server.js

import { familyTools } from '#lib/server/catalogue.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';

/** What the table compares, in order. */
const FEATURES = [
	'palette',
	'dynamic_variables',
	'fill_in_forms',
	'scripts',
	'case_propagation',
	'per_application_rules',
	'sync'
];

/** The programs that replace an abbreviation with its text. */
export function load({ params }) {
	const { t } = translator(params.lang);
	return {
		head: pageHead({
			path: ROUTES.compareExpanders,
			language: params.lang,
			title: t('compare.expanders.title'),
			description: t('compare.expanders.description')
		}),
		features: FEATURES,
		tools: familyTools(params.lang, 'hotstrings', FEATURES),
		more: [
			{ href: ROUTES.expansion, words: t('compare.expanders.ours') },
			{ href: ROUTES.compareApps, words: t('compare.expanders.next') }
		]
	};
}
