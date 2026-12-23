// apps/site/src/web/routes/(site)/[[lang=language]]/learn/glossary/[slug]/+page.server.js

import { readingEntries, readingPage } from '#lib/server/reading.server.js';

/** Every term in every language, for the prerenderer. */
export function entries() {
	return readingEntries('glossary');
}

/** One term. */
export function load({ params }) {
	return readingPage(params.lang, 'glossary', params.slug);
}
