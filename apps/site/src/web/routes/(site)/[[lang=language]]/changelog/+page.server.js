// apps/site/src/web/routes/(site)/[[lang=language]]/changelog/+page.server.js

import history from '../../../../content/data/_history/site_history.json';
import { pageHead } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { REPOSITORY, ROUTES } from '#lib/navigation.js';

/** The stable releases, from the Git tags. */
export function load({ params }) {
	const { t } = translator(params.lang);
	return {
		head: pageHead({
			language: params.lang,
			path: ROUTES.changelog,
			title: t('changelog.title'),
			description: t('changelog.description')
		}),
		releases: history.releases.map(({ version, tag, date, prereleases }) => ({
			version,
			anchor: tag,
			day: date.slice(0, 10),
			prereleases,
			href: `${REPOSITORY}/releases/tag/${tag}`
		}))
	};
}
