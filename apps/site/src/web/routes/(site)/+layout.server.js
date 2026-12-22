// apps/site/src/web/routes/(site)/+layout.server.js

import { earlyPreferencesScript } from '#lib/js/earlyPreferences.js';
import { seo } from '#lib/server/head.server.js';
import { statisticsEndpoint } from '#site-seo/lib/statistics.js';

/** What the frame of every page needs. */
export function load() {
	return { early: earlyPreferencesScript(), counted: statisticsEndpoint(seo) !== null };
}
