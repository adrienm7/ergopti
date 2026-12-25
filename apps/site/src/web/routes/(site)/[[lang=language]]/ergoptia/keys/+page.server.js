// apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/keys/+page.server.js

import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';
import { pageHead } from '#lib/server/head.server.js';
import { navigationLayer, recommendedGestures, tapHolds } from '#lib/server/recommended.server.js';

/** What the app proposes for the keys and the trackpad. */
export function load({ params }) {
	const { t } = translator(params.lang);
	return {
		head: pageHead({
			language: params.lang,
			path: ROUTES.keys,
			title: t('keys.title'),
			description: t('keys.description')
		}),
		tapHolds: tapHolds(),
		layer: navigationLayer(params.lang),
		gestures: recommendedGestures(params.lang)
	};
}
