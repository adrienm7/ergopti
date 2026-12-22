// apps/site/src/web/routes/(site)/learn/[slug]/+page.server.js

import { readingPage } from '#lib/server/reading.server.js';
import { slugs } from '#lib/server/learn.server.js';

/** Every article, for the prerenderer. */
export function entries() {
	return slugs('articles').map((slug) => ({ slug }));
}

/** One article. */
export function load({ params }) {
	return readingPage('articles', params.slug);
}
