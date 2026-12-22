// apps/site/src/web/routes/(site)/learn/[slug]/+page.server.js

import { error } from '@sveltejs/kit';
import { pageHead } from '#lib/server/head.server.js';
import { readPage, slugs } from '#lib/server/learn.server.js';

/** Every article, for the prerenderer. */
export function entries() {
	return slugs('articles').map((slug) => ({ slug }));
}

/** One article. */
export function load({ params }) {
	const article = readPage('articles', params.slug);
	if (!article) error(404);
	const { href, title, description, reviewed } = article;
	return { article, head: pageHead({ path: href, title, description, modified: reviewed }) };
}
