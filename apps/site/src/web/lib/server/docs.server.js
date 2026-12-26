// apps/site/src/web/lib/server/docs.server.js

/**
 * ==============================================================================
 * MODULE: Documentation Pages
 * DESCRIPTION:
 * The contributors' documentation: the how-to recipes and the apps' READMEs
 * have a page here, and each package keeps the one it has among the developer
 * pages. A link from one file to another becomes a link between their pages;
 * a file the site does not publish opens in the repository.
 * ==============================================================================
 */

import { posix } from 'node:path';
import { translator } from '../i18n/index.js';
import { DEFAULT_LANGUAGE } from '../i18n/languages.js';
import { REPOSITORY, ROUTES } from '../navigation.js';
import { BASE } from './build.server.js';
import { content } from './data.server.js';
import { tableRenderer } from './markdown-table.server.js';
import { renderReadme } from './readme.server.js';

const README = 'README.md';

const recipes = content.recipes.map((recipe) => ({ ...recipe, kind: 'recipe' }));
const apps = content.apps.map(({ name, dir, description, readme }) => ({
	name,
	kind: 'app',
	title: readme.title,
	description,
	source: `${dir}/${README}`,
	summary: readme.summary,
	sections: readme.sections
}));

/** Every page of the documentation, by the end of its address. */
const PAGES = new Map();
for (const entry of [...recipes, ...apps]) {
	if (PAGES.has(entry.name)) throw new Error(`docs: two pages are called ${entry.name}`);
	PAGES.set(entry.name, entry);
}

/** The page of each file and folder of the repository that has one. */
const ADDRESSES = new Map([
	...[...PAGES.values()].map(({ name, source }) => [source, `${ROUTES.docs}/${name}`]),
	...content.packages.map(({ name, dir }) => [`${dir}/${README}`, `${ROUTES.developers}/${name}`])
]);
for (const [file, address] of [...ADDRESSES])
	if (posix.basename(file) === README) ADDRESSES.set(posix.dirname(file), address);

/** The anchor GitHub gives a heading, which the files' own links name. */
const anchorOf = (heading) =>
	heading
		.toLowerCase()
		.replace(/[^\p{L}\p{N}\s_-]/gu, '')
		.replace(/\s/g, '-');

/**
 * Where a link of a documentation file leads.
 * @param {{source: string, sections: {heading: string}[]}} entry The page it is on.
 * @param {string} href The link as written.
 * @returns {string} A page of the site, a section of this one, or the file in the repository.
 */
function docLink({ source, sections }, href) {
	if (/^https?:/.test(href)) return href;
	if (href.startsWith('#'))
		return sections.some(({ heading }) => anchorOf(heading) === href.slice(1))
			? href
			: `${REPOSITORY}/blob/dev/${source}${href}`;
	const [path, anchor] = href.split('#');
	const file = posix.normalize(posix.join(posix.dirname(source), path)).replace(/\/$/, '');
	const address = ADDRESSES.get(file);
	const hash = anchor ? `#${anchor}` : '';
	return address ? `${BASE}${address}${hash}` : `${REPOSITORY}/blob/dev/${file}${hash}`;
}

/** The first sentence of a Markdown text, without its marks. */
function firstSentence(markdown) {
	const [paragraph] = markdown.split(/\n\s*\n/);
	const plain = paragraph
		.replace(/\[([^\]]+)\]\([^)]*\)/g, '$1')
		.replace(/[`*]/g, '')
		.replace(/\s+/g, ' ');
	return /^.*?[.:](?=\s|$)/.exec(plain)?.[0].replace(/:$/, '.') ?? plain;
}

/**
 * What the documentation's home lists.
 * @returns {{recipes: object[], apps: object[], packages: object[]}} A title, a route and a
 *   sentence each.
 */
export function docsIndex() {
	const entry = ({ name, title, summary, description }) => ({
		title,
		route: `${ROUTES.docs}/${name}`,
		text: description ?? firstSentence(summary)
	});
	return {
		recipes: recipes.map(entry),
		apps: apps.map(entry),
		packages: content.packages.map(({ name, package_name, description }) => ({
			title: package_name,
			route: `${ROUTES.developers}/${name}`,
			text: description
		}))
	};
}

/** The end of each page's address, for the prerenderer. */
export const docNames = () => [...PAGES.keys()];

/**
 * One page.
 * @param {string} name The end of its address.
 * @returns {object|null} Its texts, rendered; null when the documentation has no such page.
 */
export function docPage(name) {
	const entry = PAGES.get(name);
	if (!entry) return null;
	const { t } = translator(DEFAULT_LANGUAGE);
	const table = tableRenderer((count) => t('learn.table', { count }));
	const render = (markdown) =>
		renderReadme(markdown, (href) => docLink(entry, href), DEFAULT_LANGUAGE, table);
	return {
		kind: entry.kind,
		title: entry.title,
		description: entry.description ?? firstSentence(entry.summary),
		source: `${REPOSITORY}/blob/dev/${entry.source}`,
		intro: render(entry.summary),
		sections: entry.sections.map(({ heading, markdown }) => ({
			id: anchorOf(heading),
			heading,
			html: render(markdown)
		}))
	};
}
