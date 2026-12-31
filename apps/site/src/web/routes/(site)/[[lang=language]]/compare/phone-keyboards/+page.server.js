// apps/site/src/web/routes/(site)/[[lang=language]]/compare/phone-keyboards/+page.server.js

import { catalogueEntries, ourEntry } from '#lib/server/catalogue.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';

/** What the tables compare, in order: one table for each part of a keyboard. */
const PARTS = {
	writing: [
		'autocorrection',
		'word_suggestions',
		'swipe_typing',
		'several_languages',
		'text_expansion',
		'dictation',
		'handwriting',
		'morse_code',
		'emoji_search',
		'gif_search'
	],
	keys: [
		'custom_layouts',
		'number_row',
		'keyboard_resizing',
		'one_hand_mode',
		'split_keyboard',
		'floating_keyboard',
		'themes',
		'swipe_gestures',
		'physical_keyboard'
	],
	around: [
		'clipboard_history',
		'translation',
		'ai_features',
		'per_application_rules',
		'typing_statistics',
		'screen_reader_support',
		'sync',
		'offline',
		'ads',
		'open_source'
	]
};
const FEATURES = Object.values(PARTS).flat();

/** The phone keyboards of the catalogue. */
export function load({ params }) {
	const { t } = translator(params.lang);
	return {
		head: pageHead({
			language: params.lang,
			path: ROUTES.comparePhones,
			title: t('compare.phones.title'),
			description: t('compare.phones.description')
		}),
		parts: Object.entries(PARTS).map(([id, features]) => ({
			title: t(`compare.phones.parts.${id}`),
			features
		})),
		ours: ourEntry(params.lang, 'touch-keyboard', FEATURES),
		entries: catalogueEntries(params.lang, ['phone-keyboard'], FEATURES)
	};
}
