// apps/site/src/web/routes/(site)/learn/glossary/[slug]/+page.server.js

import { readingPage } from '#lib/server/reading.server.js';
import { slugs } from '#lib/server/learn.server.js';

/** Every term, for the prerenderer. */
export function entries() {
	return slugs('glossary').map((slug) => ({ slug }));
}

/** One term. */
export function load({ params }) {
	return readingPage('glossary', params.slug);
}
