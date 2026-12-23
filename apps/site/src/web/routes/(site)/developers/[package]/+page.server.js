// apps/site/src/web/routes/(site)/developers/[package]/+page.server.js

import { error } from '@sveltejs/kit';
import { board, content } from '#lib/server/data.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { renderReadme } from '#lib/server/readme.server.js';
import { translator } from '#lib/i18n/index.js';
import { REPOSITORY, ROUTES } from '#lib/navigation.js';

const { t } = translator();
/** The package that draws keyboards, whose page shows one. */
const DRAWS = 'keyviz';
const DESCRIPTION_MAX = 165;
const DESCRIPTION_MIN = 50;

/** Every package, for the prerenderer. */
export function entries() {
	return content.packages.map((entry) => ({ package: entry.name }));
}

/** A description of the length search results show. */
function summary(entry) {
	const text = `${entry.package_name}. ${entry.description}`;
	if (text.length > DESCRIPTION_MAX)
		return `${text.slice(0, text.lastIndexOf(' ', DESCRIPTION_MAX - 1))}…`;
	return text.length < DESCRIPTION_MIN ? `${text} ${t('developers.title')}.` : text;
}

/** One package's reference, from its README, its code and its changelog. */
export function load({ params }) {
	const entry = content.packages.find((item) => item.name === params.package);
	if (!entry) error(404);
	const link = (href) =>
		/^https?:/.test(href) ? href : `${REPOSITORY}/blob/dev/${entry.dir}/${href}`;
	return {
		head: pageHead({
			path: `${ROUTES.developers}/${entry.name}`,
			title: t('developers.package.title', { name: entry.package_name }),
			description: summary(entry)
		}),
		name: entry.package_name,
		board: entry.name === DRAWS ? board({ single: 'base' }) : null,
		description: entry.description,
		source: `${REPOSITORY}/tree/dev/${entry.dir}`,
		sections: entry.readme.sections.map(({ heading, markdown }) => ({
			heading,
			html: renderReadme(markdown, link)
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
