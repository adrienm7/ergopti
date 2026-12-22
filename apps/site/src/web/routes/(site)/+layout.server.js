// apps/site/src/web/routes/(site)/+layout.server.js

import { earlyPreferencesScript } from '#lib/js/earlyPreferences.js';

/** What the frame of every page needs. */
export function load() {
	return { early: earlyPreferencesScript() };
}
