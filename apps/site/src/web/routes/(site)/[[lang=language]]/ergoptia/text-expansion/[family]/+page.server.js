// apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/text-expansion/[family]/+page.server.js

import { error } from '@sveltejs/kit';
import { TRANSLATIONS } from '#lib/i18n/languages.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';
import { pageHead } from '#lib/server/head.server.js';
import { hotstringFamilies } from '#lib/server/hotstring-catalogue.server.js';

// A menu label ends with examples (« Places: idf★ = … »), which the table below it shows.
const EXAMPLES = /: .*$/;

/** Every family in every language, for the prerenderer. */
export function entries() {
	return [undefined, ...TRANSLATIONS].flatMap((lang) =>
		hotstringFamilies().map(({ id }) => ({ family: id, lang }))
	);
}

/** One family, every entry of it. */
export function load({ params }) {
	const { t, number } = translator(params.lang);
	const family = hotstringFamilies().find(({ id }) => id === params.family);
	if (!family) error(404);
	const { id, lang, count } = family;
	const name = t(`expansion.families.${id}.name`);
	return {
		head: pageHead({
			language: params.lang,
			path: `${ROUTES.expansion}/${id}`,
			title: t('expansion.family.title', { name }),
			description: t('expansion.family.description', { name, count: number(count) })
		}),
		id,
		name,
		lang,
		count,
		sections: family.sections.map(({ id, label, labelEn, entries }) => ({
			id,
			label: (params.lang === 'fr' ? label : labelEn).replace(EXAMPLES, ''),
			entries
		}))
	};
}
