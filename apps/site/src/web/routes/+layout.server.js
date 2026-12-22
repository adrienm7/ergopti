// apps/site/src/web/routes/+layout.server.js

import { BASE } from '#lib/server/build.server.js';
import { seo } from '#lib/server/head.server.js';
import { pageCounter } from '#site-seo/lib/statistics.js';

/** Where every page counts its visits, or null when this build counts none. */
export function load() {
	return { counter: pageCounter(seo, BASE) };
}
