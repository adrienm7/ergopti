// apps/site/src/web/routes/(site)/compare/apps/+page.server.js

import { catalogueEntries } from '#lib/server/catalogue.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';

const { t } = translator();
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
	'gui_configuration',
	'keyboard_layout_install',
	'ai_features'
];

/** The apps of the catalogue. */
export function load() {
	return {
		head: pageHead({
			path: ROUTES.compareApps,
			title: t('compare.apps.title'),
			description: t('compare.apps.description')
		}),
		features: FEATURES,
		entries: catalogueEntries(CATEGORIES, FEATURES)
	};
}
