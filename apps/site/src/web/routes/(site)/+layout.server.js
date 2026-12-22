// apps/site/src/web/routes/(site)/+layout.server.js

import { earlyPreferencesScript } from '#lib/js/earlyPreferences.js';
import { IS_COPY } from '#lib/server/build.server.js';
import { seo } from '#lib/server/head.server.js';

/** What the frame of every page needs. */
export function load() {
	return { early: earlyPreferencesScript(), original: IS_COPY ? seo.origin : null };
}
