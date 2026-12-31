// apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/features/[feature=feature]/+page.server.js

import { error } from '@sveltejs/kit';
import { translator } from '#lib/i18n/index.js';
import { LANGUAGES, TRANSLATIONS, inLanguage } from '#lib/i18n/languages.js';
import { ROUTES } from '#lib/navigation.js';
import { featureGuide, guidedFeatures } from '#lib/server/features.server.js';
import { pageHead, seo } from '#lib/server/head.server.js';
import { phonePictures } from '#lib/server/phone-pictures.server.js';
import { breadcrumbList } from '#site-seo/lib/jsonld.js';

/** One page per guide and language. */
export function entries() {
	return guidedFeatures().flatMap((feature) =>
		LANGUAGES.map((language) => ({
			feature,
			lang: TRANSLATIONS.includes(language) ? language : undefined
		}))
	);
}

/** The title search results show whole: the name alone when it is long. */
function titleOf({ name }, t) {
	const title = t('features.guide.title', { name });
	return title.length > seo.gate.title_max ? name : title;
}

/** A description of the length search results show: a short one says what the page holds. */
function descriptionOf({ summary }, t) {
	return summary.length < seo.gate.description_min
		? `${summary} ${t('features.guide.description')}`
		: summary;
}

/** How one feature is used. */
export function load({ params }) {
	const { feature: id, lang } = params;
	if (!guidedFeatures().includes(id)) error(404);
	const { t } = translator(lang);
	const guide = featureGuide(id, lang);
	const path = `${ROUTES.features}/${id}`;
	const at = (route) => inLanguage(lang ?? LANGUAGES[0], route).path;
	return {
		head: pageHead({
			language: lang,
			path,
			title: titleOf(guide, t),
			description: descriptionOf(guide, t),
			jsonld: [
				breadcrumbList(seo, [
					{ name: t('products.app'), path: at(ROUTES.app) },
					{ name: t('features.name'), path: at(ROUTES.features) },
					{ name: guide.name, path: at(path) }
				])
			]
		}),
		...guide,
		pictures: guide.picture ? Object.values(phonePictures([guide.picture])) : []
	};
}
