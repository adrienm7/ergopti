// apps/site/src/web/routes/(site)/[[lang=language]]/learn/blog/[slug]/+page.server.js

import { readingEntries, readingPage } from '#lib/server/reading.server.js';

/** Every post in every language, for the prerenderer. */
export function entries() {
	return readingEntries('posts');
}

/** One post. */
export function load({ params }) {
	return readingPage(params.lang, 'posts', params.slug);
}
