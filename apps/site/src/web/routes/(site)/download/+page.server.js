// apps/site/src/web/routes/(site)/download/+page.server.js

import history from '../../../content/data/_history/site_history.json';
import { content } from '#lib/server/data.server.js';
import { DOWNLOADS } from '#lib/server/downloads.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';

const { t } = translator();

/** The files of the latest stable release, per system. */
export function load() {
	const [latest] = history.releases;
	return {
		head: pageHead({
			path: ROUTES.download,
			title: t('download.title'),
			description: t('download.description')
		}),
		version: latest.version,
		day: latest.date.slice(0, 10),
		systems: Object.entries(DOWNLOADS).map(([id, { app, layout }]) => ({
			id,
			app,
			layout,
			status: content.platforms[id].status
		}))
	};
}
