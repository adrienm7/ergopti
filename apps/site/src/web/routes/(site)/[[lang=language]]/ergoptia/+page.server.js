// apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/+page.server.js

import { figures } from '../../../../content/data/catalog/app_figures.json';
import { app as SHOWN } from '../../../../content/data/catalog/shown_features.json';
import { content, hotstring, requiredValue } from '#lib/server/data.server.js';
import { softwareApplication } from '#site-seo/lib/jsonld.js';
import { shownFeatures } from '#lib/server/features.server.js';
import { pageHead, seo } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { appDownloads, mainDownload } from '#lib/server/downloads.server.js';
import { hotstringFamilies } from '#lib/server/hotstring-catalogue.server.js';
import { ROUTES } from '#lib/navigation.js';
import products from '#manifest/products.json' with { type: 'json' };

// The data keys name the app by its folder.
const app = products.products.app.current.slug;

/** The app page's data, read at build time. */
export function load({ params }) {
	const { t, list } = translator(params.lang);
	const { counts } = content;
	return {
		head: pageHead({
			language: params.lang,
			path: ROUTES.app,
			title: t('app.title'),
			description: t('app.description'),
			jsonld: [
				softwareApplication(seo, {
					name: t('products.app'),
					description: t('app.description'),
					path: ROUTES.app,
					category: 'UtilitiesApplication',
					operatingSystem: 'Windows, macOS, Linux, Android'
				})
			]
		}),
		expansions: list('app.expansion.shown').map(hotstring),
		entries: hotstringFamilies().reduce((sum, { count }) => sum + count, 0),
		features: shownFeatures(SHOWN, 'windows', params.lang),
		threshold: requiredValue(`tap_hold.${app}.default_activation_ms`),
		counts: {
			hotstrings: counts.hotstrings,
			settings: counts.settings,
			languages: counts.ui_languages.length
		},
		figures,
		main: mainDownload(params.lang),
		systems: appDownloads(params.lang)
	};
}
