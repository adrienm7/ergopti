// apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/features/+page.server.js

import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';
import { comparedFeatures, featureSystems } from '#lib/server/features.server.js';
import { pageHead } from '#lib/server/head.server.js';

/** Every feature against the systems, read from the features of the modules at build time. */
export function load({ params }) {
	const { t } = translator(params.lang);
	const features = comparedFeatures(params.lang);
	return {
		head: pageHead({
			language: params.lang,
			path: ROUTES.features,
			title: t('features.title'),
			description: t('features.description', { count: features.count })
		}),
		systems: featureSystems(params.lang),
		...features
	};
}
