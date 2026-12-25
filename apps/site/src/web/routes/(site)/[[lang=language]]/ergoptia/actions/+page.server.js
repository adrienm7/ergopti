// apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/actions/+page.server.js

import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';
import { actionList } from '#lib/server/actions.server.js';
import { pageHead } from '#lib/server/head.server.js';

/** Every action of the app, as its pickers order them. */
export function load({ params }) {
	const { t } = translator(params.lang);
	const { count, parts } = actionList(params.lang);
	return {
		head: pageHead({
			language: params.lang,
			path: ROUTES.actions,
			title: t('actions.title'),
			description: t('actions.description', { count })
		}),
		count,
		parts
	};
}
