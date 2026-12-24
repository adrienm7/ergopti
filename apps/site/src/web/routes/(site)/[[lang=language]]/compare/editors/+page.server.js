// apps/site/src/web/routes/(site)/[[lang=language]]/compare/editors/+page.server.js

import { familyTools } from '#lib/server/catalogue.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';

/** What the table compares, in order. */
const FEATURES = [
	'windows_layout',
	'macos_layout',
	'linux_layout',
	'phone_layout',
	'dead_keys',
	'gui_configuration'
];

/** The programs that make a keyboard layout. */
export function load({ params }) {
	const { t } = translator(params.lang);
	return {
		head: pageHead({
			path: ROUTES.compareEditors,
			language: params.lang,
			title: t('compare.editors.title'),
			description: t('compare.editors.description')
		}),
		features: FEATURES,
		tools: familyTools(params.lang, 'editor', FEATURES),
		more: [
			{ href: ROUTES.lab, words: t('compare.editors.ours') },
			{ href: ROUTES.compareAnalyzers, words: t('compare.editors.next') }
		]
	};
}
