// apps/site/src/web/routes/(site)/[[lang=language]]/legal/[page]/+page.server.js

import { error } from '@sveltejs/kit';
import { DEFAULT_LANGUAGE, LANGUAGES } from '#lib/i18n/languages.js';
import { LEGAL_PUBLISHED } from '#lib/navigation.js';
import { pageHead, seo } from '#lib/server/head.server.js';
import { LEGAL_PAGES, legalPage } from '#lib/server/legal.server.js';

/** Every page in every language, for the prerenderer; none before the publisher approves them. */
export function entries() {
	if (!LEGAL_PUBLISHED) return [];
	return LANGUAGES.flatMap((language) =>
		LEGAL_PAGES.map((page) => ({
			page,
			lang: language === DEFAULT_LANGUAGE ? undefined : language
		}))
	);
}

/** A legal page in the language of its address. */
export function load({ params }) {
	if (!LEGAL_PAGES.includes(params.page)) error(404);
	const page = legalPage(params.lang ?? DEFAULT_LANGUAGE, params.page);
	return {
		...page,
		head: pageHead({
			language: params.lang,
			path: `/legal/${params.page}`,
			title: `${page.title} — ${seo.site_name}`,
			description: page.description
		})
	};
}
