// apps/site/src/web/routes/(site)/[[lang=language]]/learn/[slug]/+page.server.js

import { readingEntries, readingPage } from '#lib/server/reading.server.js';

/** Every article in every language, for the prerenderer. */
export function entries() {
	return readingEntries('articles');
}

/** One article. */
export function load({ params }) {
	return readingPage(params.lang, 'articles', params.slug);
}
