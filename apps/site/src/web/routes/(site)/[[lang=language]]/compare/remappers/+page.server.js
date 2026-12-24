// apps/site/src/web/routes/(site)/[[lang=language]]/compare/remappers/+page.server.js

import products from '#manifest/products.json' with { type: 'json' };
import { familyTools } from '#lib/server/catalogue.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';

/** What the table compares, in order. */
const FEATURES = [
	'key_remapping',
	'tap_hold',
	'home_row_mods',
	'layers',
	'combos_chords',
	'per_application_rules',
	'gui_configuration'
];

/** The programs, and the keyboard firmware, that change what a key does. */
export function load({ params }) {
	const { t } = translator(params.lang);
	return {
		head: pageHead({
			path: ROUTES.compareRemappers,
			language: params.lang,
			title: t('compare.remappers.title'),
			description: t('compare.remappers.description')
		}),
		features: FEATURES,
		tools: familyTools(params.lang, products.products.app.current.folder, FEATURES),
		more: [
			{ href: ROUTES.app, words: t('compare.remappers.ours') },
			{ href: ROUTES.compareApps, words: t('compare.remappers.next') }
		]
	};
}
