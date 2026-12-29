// apps/site/src/web/routes/(site)/[[lang=language]]/compare/apps/+page.server.js

import products from '#manifest/products.json' with { type: 'json' };
import { catalogueEntries, ourEntry } from '#lib/server/catalogue.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';

const CATEGORIES = [
	'remapper',
	'text-expander',
	'automation',
	'layout-editor',
	'firmware',
	'launcher'
];
/** What the table compares, in order. */
const FEATURES = [
	'key_remapping',
	'layers',
	'tap_hold',
	'combos_chords',
	'per_application_rules',
	'text_expansion',
	'autocorrection',
	'gui_configuration',
	'keyboard_layout_install',
	'typing_statistics',
	'clipboard_history',
	'touchpad_gestures',
	'ai_features',
	'open_source'
];

/** The apps of the catalogue. */
export function load({ params }) {
	const { t } = translator(params.lang);
	return {
		head: pageHead({
			language: params.lang,
			path: ROUTES.compareApps,
			title: t('compare.apps.title'),
			description: t('compare.apps.description')
		}),
		features: FEATURES,
		ours: ourEntry(params.lang, products.products.app.current.folder, FEATURES),
		entries: catalogueEntries(params.lang, CATEGORIES, FEATURES)
	};
}
