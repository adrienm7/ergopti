// apps/site/src/web/routes/(site)/[[lang=language]]/download/+page.server.js

import {
	appDownloads,
	DOWNLOADS,
	INSTALL_COMMAND,
	latestRelease,
	mainDownload,
	PRINTABLES
} from '#lib/server/downloads.server.js';
import { pageHead, seo } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { DEFAULT_LANGUAGE, inLanguage } from '#lib/i18n/languages.js';
import { ROUTES } from '#lib/navigation.js';

/** The files of the latest stable release, per system. */
export function load({ params }) {
	const { t } = translator(params.lang);
	return {
		head: pageHead({
			language: params.lang,
			path: ROUTES.download,
			title: t('download.title'),
			description: t('download.description')
		}),
		address: seo.origin + inLanguage(params.lang ?? DEFAULT_LANGUAGE, ROUTES.download).path,
		...latestRelease(),
		main: mainDownload(params.lang),
		printables: Object.entries(PRINTABLES),
		systems: appDownloads(params.lang).map((system) => ({
			...system,
			layout: DOWNLOADS[system.id].layout,
			// The files alone do not install themselves on Linux: the command does.
			command: system.id === 'linux' ? INSTALL_COMMAND : null
		}))
	};
}
