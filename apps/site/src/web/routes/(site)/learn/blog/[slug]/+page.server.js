// apps/site/src/web/routes/(site)/learn/blog/[slug]/+page.server.js

import { readingPage } from '#lib/server/reading.server.js';
import { slugs } from '#lib/server/learn.server.js';

/** Every post, for the prerenderer. */
export function entries() {
	return slugs('posts').map((slug) => ({ slug }));
}

/** One post. */
export function load({ params }) {
	return readingPage('posts', params.slug);
}
