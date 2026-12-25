// apps/site/src/web/routes/(site)/[[lang=language]]/developers/[package]/+page.server.js

import { error } from '@sveltejs/kit';
import { board } from '#lib/server/data.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { keyboardWords } from '#lib/server/keyboard-words.server.js';
import { tableRenderer } from '#lib/server/markdown-table.server.js';
import { packagesIn } from '#lib/server/packages.server.js';
import { renderReadme } from '#lib/server/readme.server.js';
import { translator } from '#lib/i18n/index.js';
import { DEFAULT_LANGUAGE, LANGUAGES } from '#lib/i18n/languages.js';
import { REPOSITORY, ROUTES } from '#lib/navigation.js';

/** The package that draws keyboards, whose page shows one. */
const DRAWS = 'keyviz';
const DESCRIPTION_MAX = 165;
const DESCRIPTION_MIN = 50;

/** Every package in every language, for the prerenderer. */
export function entries() {
	return LANGUAGES.flatMap((language) =>
		packagesIn(language).map((entry) => ({
			package: entry.name,
			lang: language === DEFAULT_LANGUAGE ? undefined : language
		}))
	);
}

/** A description of the length search results show. */
function summary(entry, t) {
	const text = `${entry.package_name}. ${entry.description}`;
	if (text.length > DESCRIPTION_MAX)
		return `${text.slice(0, text.lastIndexOf(' ', DESCRIPTION_MAX - 1))}…`;
	return text.length < DESCRIPTION_MIN ? `${text} ${t('developers.title')}.` : text;
}

/** One package's reference, from its README, its code and its changelog. */
export function load({ params }) {
	const { t } = translator(params.lang);
	const entry = packagesIn(params.lang).find((item) => item.name === params.package);
	if (!entry) error(404);
	const link = (href) =>
		/^https?:/.test(href) ? href : `${REPOSITORY}/blob/dev/${entry.dir}/${href}`;
	const table = tableRenderer((count) => t('learn.table', { count }));
	return {
		head: pageHead({
			language: params.lang,
			path: `${ROUTES.developers}/${entry.name}`,
			title: t('developers.package.title', { name: entry.package_name }),
			description: summary(entry, t)
		}),
		name: entry.package_name,
		board:
			entry.name === DRAWS
				? { svg: board({ single: 'base' }), words: keyboardWords(params.lang) }
				: null,
		description: entry.description,
		source: `${REPOSITORY}/tree/dev/${entry.dir}`,
		sections: entry.sections.map(({ heading, markdown }) => ({
			heading,
			html: renderReadme(markdown, link, params.lang, table)
		})),
		items: entry.api.items.map((item) => ({
			...item,
			source: `${REPOSITORY}/blob/dev/${item.source}`
		})),
		changes: entry.changelog.map(({ version, date, entries: lines }) => ({
			version,
			date,
			lines: lines.map((line) => renderReadme(line, link))
		}))
	};
}
