// apps/site/src/web/routes/(site)/[[lang=language]]/learn/layouts/[slug]/+page.server.js

import { layoutBoard, layoutMeasures } from '#lib/server/layouts.server.js';
import { translator } from '#lib/i18n/index.js';
import { DEFAULT_LANGUAGE } from '#lib/i18n/languages.js';
import { readingEntries, readingPage } from '#lib/server/reading.server.js';

/** Every layout in every language, for the prerenderer. */
export function entries() {
	return readingEntries('layouts');
}

/** One layout: its text, then its measures. */
export function load({ params }) {
	const { page, head } = readingPage(params.lang, 'layouts', params.slug);
	const tables = layoutMeasures(params.lang, page);
	const { t } = translator(params.lang ?? DEFAULT_LANGUAGE);
	const measures = { id: 'measures', text: t('learn.layouts.measures.title') };
	if (tables.length) page.contents = [...page.contents, measures];
	return { page, head, tables, board: layoutBoard(page, params.lang) };
}
