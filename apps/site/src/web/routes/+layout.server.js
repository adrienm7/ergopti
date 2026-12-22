// apps/site/src/web/routes/+layout.server.js

import { seo } from '#lib/server/head.server.js';
import { pageCounter } from '#site-seo/lib/statistics.js';

// The base path of this build, as vite.config.js reads it.
const BASE = process.env.BASE_PATH ?? '';

/** Where every page counts its visits, or null when this build counts none. */
export function load() {
	return { counter: pageCounter(seo, BASE) };
}
