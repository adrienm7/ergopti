// apps/site/src/web/routes/(site)/[[lang=language]]/compare/[pair]/+page.server.js

import { error } from '@sveltejs/kit';
import { breadcrumbList, faqPage } from '#site-seo/lib/jsonld.js';
import { translator } from '#lib/i18n/index.js';
import { DEFAULT_LANGUAGE, LANGUAGES, inLanguage } from '#lib/i18n/languages.js';
import { ROUTES } from '#lib/navigation.js';
import { pageHead, seo } from '#lib/server/head.server.js';
import { pairAddresses, pairPage } from '#lib/server/pairs.server.js';

/** Every pair in every language, for the prerenderer. */
export function entries() {
	return pairAddresses().flatMap((pair) =>
		LANGUAGES.map((language) =>
			language === DEFAULT_LANGUAGE ? { pair } : { lang: language, pair }
		)
	);
}

/** Two layouts, their figures computed at build time. */
export function load({ params }) {
	const page = pairPage(params.lang, params.pair);
	if (!page) error(404);
	const { t } = translator(params.lang);
	const { title, description, heading, questions } = page.words;
	const address = (route) => inLanguage(params.lang ?? DEFAULT_LANGUAGE, route).path;
	return {
		...page,
		head: pageHead({
			language: params.lang,
			path: page.path,
			title,
			description,
			modified: page.reviewed,
			jsonld: [
				breadcrumbList(seo, [
					{ name: t('compare.subnav.label'), path: address(ROUTES.compare) },
					{ name: heading, path: address(page.path) }
				]),
				faqPage(questions.items)
			]
		})
	};
}
