// apps/site/src/web/routes/(site)/ergoptia/text-expansion/variables/+page.server.js

import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';
import { pageHead } from '#lib/server/head.server.js';
import { templateList } from '#lib/server/template-variables.server.js';

const { t } = translator();

/** Every variable and filter an abbreviation can hold. */
export function load() {
	const { count, families, refusals } = templateList();
	return {
		head: pageHead({
			path: ROUTES.variables,
			title: t('variables.title'),
			description: t('variables.description', { count })
		}),
		count,
		families,
		refusals
	};
}
