// apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/text-expansion/variables/+page.server.js

import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';
import { pageHead } from '#lib/server/head.server.js';
import { templateList } from '#lib/server/template-variables.server.js';

/** Every variable and filter an abbreviation can hold. */
export function load({ params }) {
	const { t } = translator(params.lang);
	const { count, families, refusals, names, scripts } = templateList(params.lang);
	return {
		head: pageHead({
			language: params.lang,
			path: ROUTES.variables,
			title: t('variables.title'),
			description: t('variables.description', { count })
		}),
		count,
		families,
		refusals,
		names,
		scripts
	};
}
