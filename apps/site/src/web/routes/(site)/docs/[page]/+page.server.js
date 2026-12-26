// apps/site/src/web/routes/(site)/docs/[page]/+page.server.js

import { error } from '@sveltejs/kit';
import { docNames, docPage } from '#lib/server/docs.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';

/** Every page, for the prerenderer. */
export function entries() {
	return docNames().map((page) => ({ page }));
}

/** One recipe or one app, from its file. */
export function load({ params }) {
	const { t } = translator();
	const page = docPage(params.page);
	if (!page) error(404);
	const { kind, title, description } = page;
	return {
		...page,
		head: pageHead({
			path: `${ROUTES.docs}/${params.page}`,
			title: kind === 'app' ? t('docs.app_title', { name: title }) : `${title} — ${t('nav.docs')}`,
			description
		})
	};
}
