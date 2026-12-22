// apps/site/src/web/routes/+layout.server.js

import { seo } from '#lib/server/head.server.js';
import { statisticsEndpoint } from '#site-seo/lib/statistics.js';

/** Where every page counts its visits, or null while the site has no counter. */
export function load() {
	return { counter: statisticsEndpoint(seo) };
}
