// apps/site/src/web/routes/(site)/[[lang=language]]/download/+page.server.js

import history from '../../../../content/data/_history/site_history.json';
import { appDownloads, DOWNLOADS } from '#lib/server/downloads.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';

/** The files of the latest stable release, per system. */
export function load({ params }) {
	const { t } = translator(params.lang);
	const [latest] = history.releases;
	return {
		head: pageHead({
			language: params.lang,
			path: ROUTES.download,
			title: t('download.title'),
			description: t('download.description')
		}),
		version: latest.version,
		day: latest.date.slice(0, 10),
		systems: appDownloads(params.lang).map((system) => ({
			...system,
			layout: DOWNLOADS[system.id].layout
		}))
	};
}
