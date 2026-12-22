// apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/text-expansion/+page.server.js

import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';
import { pageHead } from '#lib/server/head.server.js';
import { templateList } from '#lib/server/template-variables.server.js';
import { hotstringFamilies } from '#lib/server/hotstring-catalogue.server.js';

/** The families of abbreviations and corrections that work on any layout. */
export function load({ params }) {
	const { t, number } = translator(params.lang);
	const families = hotstringFamilies().map(({ id, lang, count, sections }) => ({
		id,
		lang,
		count,
		example: sections[0].entries[0]
	}));
	const count = families.reduce((sum, family) => sum + family.count, 0);
	return {
		head: pageHead({
			language: params.lang,
			path: ROUTES.expansion,
			title: t('expansion.title'),
			description: t('expansion.description', { count: number(count) })
		}),
		count,
		families,
		variables: templateList().count
	};
}
