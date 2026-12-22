// apps/site/src/web/routes/(site)/ergoptia/+page.server.js

import { content, hotstring, requiredValue } from '#lib/server/data.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { LATEST_RELEASE, ROUTES } from '#lib/navigation.js';

const { t } = translator();
const SHOWN = ['asap★', 'gpo★', 'fb★', 'coeur'];

// The files of the latest stable release. The macOS file has had two names, so
// its card opens the release page, which always lists the right one.
const DOWNLOADS = {
	windows: `${LATEST_RELEASE}/download/${content.products.app.asset_stem}.exe`,
	macos: LATEST_RELEASE,
	linux: `${LATEST_RELEASE}/download/${content.products.app.asset_stem}-x86_64.AppImage`
};

/** The app page's data, read at build time. */
export function load() {
	return {
		head: pageHead({
			path: ROUTES.app,
			title: t('app.title'),
			description: t('app.description')
		}),
		expansions: SHOWN.map(hotstring),
		hotstrings: content.counts.hotstrings,
		actions: content.counts.actions,
		threshold: requiredValue('tap_hold.ergoptia.default_activation_ms'),
		platforms: Object.entries(DOWNLOADS).map(([id, href]) => ({
			id,
			href,
			status: content.platforms[id].status,
			gaps: content.platforms[id].gaps.map((gap) => gap.reason)
		}))
	};
}
