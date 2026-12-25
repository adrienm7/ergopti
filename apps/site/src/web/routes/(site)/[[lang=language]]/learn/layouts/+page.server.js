// apps/site/src/web/routes/(site)/[[lang=language]]/learn/layouts/+page.server.js

import { pageHead } from '#lib/server/head.server.js';
import { card, slugs } from '#lib/server/learn.server.js';
import { translator } from '#lib/i18n/index.js';
import { DEFAULT_LANGUAGE } from '#lib/i18n/languages.js';
import { ROUTES } from '#lib/navigation.js';

/** Every layout that has its page, in alphabetical order, French ones first. */
export function load({ params }) {
	const language = params.lang ?? DEFAULT_LANGUAGE;
	const { t } = translator(language);
	const layouts = slugs(language, 'layouts')
		.map((slug) => card(language, 'layouts', slug))
		.sort((a, b) => a.title.localeCompare(b.title, language));
	const types = (code) => (layout) => layout.madeFor.includes(code);
	return {
		head: pageHead({
			language,
			path: ROUTES.layouts,
			title: t('learn.layouts.title'),
			description: t('learn.layouts.description')
		}),
		groups: [
			{ id: 'french', layouts: layouts.filter(types('fr')) },
			{ id: 'english', layouts: layouts.filter((layout) => !types('fr')(layout)) }
		]
	};
}
