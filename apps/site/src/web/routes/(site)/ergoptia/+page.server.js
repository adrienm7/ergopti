// apps/site/src/web/routes/(site)/ergoptia/+page.server.js

import { content, hotstring, requiredValue } from '#lib/server/data.server.js';
import { softwareApplication } from '#site-seo/lib/jsonld.js';
import { pageHead, seo } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { DOWNLOADS } from '#lib/server/downloads.server.js';
import { ROUTES } from '#lib/navigation.js';
import products from '#manifest/products.json' with { type: 'json' };

const { t } = translator();
// The data keys name the app by its folder.
const app = products.products.app.current.slug;
const SHOWN = ['asap★', 'gpo★', 'fb★', 'coeur'];

/** The app page's data, read at build time. */
export function load() {
	return {
		head: pageHead({
			path: ROUTES.app,
			title: t('app.title'),
			description: t('app.description'),
			jsonld: [
				softwareApplication(seo, {
					name: t('products.app'),
					description: t('app.description'),
					path: ROUTES.app,
					category: 'UtilitiesApplication',
					operatingSystem: 'Windows, macOS, Linux'
				})
			]
		}),
		expansions: SHOWN.map(hotstring),
		hotstrings: content.counts.hotstrings,
		actions: content.counts.actions,
		threshold: requiredValue(`tap_hold.${app}.default_activation_ms`),
		platforms: Object.entries(DOWNLOADS).map(([id, { app }]) => ({
			id,
			href: app,
			status: content.platforms[id].status,
			gaps: content.platforms[id].gaps.map((gap) => gap.reason)
		}))
	};
}
