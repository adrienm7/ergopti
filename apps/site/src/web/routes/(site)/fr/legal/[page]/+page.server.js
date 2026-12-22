// apps/site/src/web/routes/(site)/fr/legal/[page]/+page.server.js

import { error } from '@sveltejs/kit';
import { LEGAL_PAGES } from '#lib/server/legal.server.js';
import { legalRoute } from '#lib/server/legal-route.server.js';

/** Every page, for the prerenderer. */
export function entries() {
	return LEGAL_PAGES.map((page) => ({ page }));
}

/** The French version of a legal page. */
export function load({ params }) {
	if (!LEGAL_PAGES.includes(params.page)) error(404);
	return legalRoute('fr', params.page);
}
