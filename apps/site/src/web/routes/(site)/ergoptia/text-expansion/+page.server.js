// apps/site/src/web/routes/(site)/ergoptia/text-expansion/+page.server.js

import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';
import { pageHead } from '#lib/server/head.server.js';
import { hotstringFamilies } from '#lib/server/hotstring-catalogue.server.js';

const { t, number } = translator();
const SHOWN = 4;

/** The families of abbreviations and corrections that work on any layout. */
export function load() {
	const families = hotstringFamilies().map(({ id, lang, count, sections }) => ({
		id,
		lang,
		count,
		examples: sections.flatMap(({ entries }) => entries.slice(0, 1)).slice(0, SHOWN)
	}));
	const count = families.reduce((sum, family) => sum + family.count, 0);
	return {
		head: pageHead({
			path: ROUTES.expansion,
			title: t('expansion.title'),
			description: t('expansion.description', { count: number(count) })
		}),
		count,
		families
	};
}
