// apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/features/[system]/+page.server.js

import { error } from '@sveltejs/kit';
import { translator } from '#lib/i18n/index.js';
import { LANGUAGES, TRANSLATIONS } from '#lib/i18n/languages.js';
import { DOWNLOAD_PAGES, FEATURE_PAGES, ROUTES } from '#lib/navigation.js';
import { featureSystems, systemFeatures } from '#lib/server/features.server.js';
import { pageHead, seo } from '#lib/server/head.server.js';
import { phonePictures } from '#lib/server/phone-pictures.server.js';
import { inLanguage } from '#lib/i18n/languages.js';
import { breadcrumbList, softwareApplication } from '#site-seo/lib/jsonld.js';

/** The kind of program, in the words of schema.org. */
const CATEGORY = 'UtilitiesApplication';

/** One page per system and language. */
export function entries() {
	return Object.keys(FEATURE_PAGES).flatMap((system) =>
		LANGUAGES.map((language) => ({
			system,
			lang: TRANSLATIONS.includes(language) ? language : undefined
		}))
	);
}

/** What the app does on one system. */
export function load({ params }) {
	const { system: id, lang } = params;
	if (!Object.hasOwn(FEATURE_PAGES, id)) error(404);
	const { t } = translator(lang);
	const system = featureSystems(lang).find((one) => one.id === id);
	const features = systemFeatures(id, lang);
	const at = (route) => inLanguage(lang ?? LANGUAGES[0], route).path;
	const description = t('features.system.description', {
		system: system.name,
		count: features.count
	});
	const listed = features.parts.flatMap((part) => part.features);
	const app = softwareApplication(seo, {
		name: t('products.app'),
		description,
		path: at(FEATURE_PAGES[id]),
		category: CATEGORY,
		operatingSystem: system.name,
		featureList: listed.map(({ name }) => name)
	});
	const crumbs = breadcrumbList(seo, [
		{ name: t('products.app'), path: at(ROUTES.app) },
		{ name: t('features.name'), path: at(ROUTES.features) },
		{ name: system.name, path: at(FEATURE_PAGES[id]) }
	]);
	return {
		head: pageHead({
			language: lang,
			path: FEATURE_PAGES[id],
			title: t('features.system.title', { system: system.name }),
			description,
			// Nothing to install: no offer of an application that nobody can have.
			jsonld: system.published ? [app, crumbs] : [crumbs]
		}),
		system,
		download: DOWNLOAD_PAGES[id] ?? null,
		pictures: phonePictures(listed.map(({ picture }) => picture).filter(Boolean)),
		...features
	};
}
