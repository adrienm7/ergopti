// apps/site/src/web/routes/(site)/ergoptia/text-expansion/[family]/+page.server.js

import { error } from '@sveltejs/kit';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';
import { pageHead } from '#lib/server/head.server.js';
import { hotstringFamilies } from '#lib/server/hotstring-catalogue.server.js';

const { t, number } = translator();
// A menu label ends with examples (« Places: idf★ = … »), which the table below it shows.
const EXAMPLES = /: .*$/;

/** Every family, for the prerenderer. */
export function entries() {
	return hotstringFamilies().map(({ id }) => ({ family: id }));
}

/** One family, every entry of it. */
export function load({ params }) {
	const family = hotstringFamilies().find(({ id }) => id === params.family);
	if (!family) error(404);
	const { id, lang, count } = family;
	const name = t(`expansion.families.${id}.name`);
	return {
		head: pageHead({
			path: `${ROUTES.expansion}/${id}`,
			title: t('expansion.family.title', { name }),
			description: t('expansion.family.description', { name, count: number(count) })
		}),
		id,
		name,
		lang,
		count,
		sections: family.sections.map(({ id, labelEn, entries }) => ({
			id,
			label: labelEn.replace(EXAMPLES, ''),
			entries
		}))
	};
}
