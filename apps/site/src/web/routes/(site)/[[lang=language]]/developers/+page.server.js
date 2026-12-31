// apps/site/src/web/routes/(site)/[[lang=language]]/developers/+page.server.js

import { packagesIn } from '#lib/server/packages.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';

const GROUPS = ['layout', 'analysis', 'features', 'core', 'services'];

/** The packages by group. */
export function load({ params }) {
	const { t } = translator(params.lang);
	const packages = packagesIn(params.lang);
	const unknown = packages.find((entry) => !GROUPS.includes(entry.group));
	if (unknown) throw new Error(`developers: ${unknown.name} is in no listed group`);
	return {
		head: pageHead({
			language: params.lang,
			path: ROUTES.developers,
			title: t('developers.title'),
			description: t('developers.description')
		}),
		count: packages.length,
		groups: GROUPS.map((id) => ({
			id,
			packages: packages
				.filter((entry) => entry.group === id)
				.map(({ name, package_name, description, api }) => ({
					name,
					package_name,
					description,
					items: api.items.length
				}))
		}))
	};
}
