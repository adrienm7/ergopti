// apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/ai/+page.server.js

import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';
import { pageHead } from '#lib/server/head.server.js';
import { aiData } from '#lib/server/ai-catalogue.server.js';

// A driver label starts with its menu's own mark (« ●○○ », « ✎ »).
const MENU_MARK = /^[^\p{L}]+/u;
// « 1 advanced req. with {n} prediction{s} »: the count is the reader's own setting.
const COUNT_SLOT = /\{[a-z]+\}/;

/** The app's local AI, read from the files the app loads. */
export function load({ params }) {
	const { t } = translator(params.lang);
	const data = aiData();
	return {
		head: pageHead({
			language: params.lang,
			path: ROUTES.ai,
			title: t('ai.title'),
			description: t('ai.description')
		}),
		makers: data.aiProviders.map(({ name, families, modelCount, range }) => ({
			name,
			families,
			models: modelCount,
			range
		})),
		models: data.aiTotalModels,
		range: data.aiParamRange,
		providers: data.apiProviders.map(({ label }) => label),
		profiles: data.aiProfiles
			.map(({ label, labelEn }) => (params.lang === 'fr' ? label : labelEn).replace(MENU_MARK, ''))
			.filter((label) => !COUNT_SLOT.test(label)),
		defaults: data.llmDefaults
	};
}
