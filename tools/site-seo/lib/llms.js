// tools/site-seo/lib/llms.js

/**
 * ==============================================================================
 * MODULE: llms.txt and llms-full.txt
 * DESCRIPTION:
 * Generates the llms.txt map (llmstxt.org format: title, summary, sections of
 * links with their descriptions) and one llms-full.txt per language (the
 * reading text of its indexable pages, as Markdown) from the prerendered pages, so both always
 * describe the site that is published.
 *
 * FEATURES & RATIONALE:
 * 1. Sections come from path prefixes in the config; the default locale's
 *    pages are listed by section, each other locale in its own section.
 * 2. The Markdown keeps what answer engines quote: headings, paragraphs, lists,
 *    tables, code and links with absolute URLs; navigation, scripts, hidden
 *    and decorative content are dropped.
 * 3. Each llms-full.txt has a size ceiling; going past it fails the build rather
 *    than truncating a page silently.
 * 4. The pages below a path of llms.full_leaves_out say again, one system at a time, what
 *    the page at that path says: llms.txt leads to them, the full text does not repeat them.
 * 5. A page of llms.full_once is a list that no language changes: the full text of the default
 *    language holds it, the others lead there.
 * ==============================================================================
 */

import { absoluteUrl, localeOf } from './config.js';
import { isHidden } from './html.js';
import { resolveLink } from './site-pages.js';
import { sitemapPages } from './sitemap.js';

function sectionOf(config, page) {
	const { locale, neutral } = localeOf(config, page.path);
	if (locale.code !== config.default_locale) return `Pages in ${locale.hreflang}`;
	const matching = config.llms.sections.find((section) =>
		section.prefixes.some((prefix) => neutral === prefix || neutral.startsWith(`${prefix}/`))
	);
	if (neutral === '/') return null;
	return matching ? matching.title : config.llms.other_section;
}

/**
 * Builds llms.txt.
 * @param {Readonly<object>} config The validated configuration.
 * @param {Array<object>} pages Page records.
 * @returns {string} The Markdown text.
 */
export function buildLlmsTxt(config, pages) {
	const indexable = sitemapPages(pages);
	const home = indexable.find((page) => page.path === '/');
	const order = [
		...config.llms.sections.map((section) => section.title),
		config.llms.other_section
	];
	const groups = new Map();
	for (const page of indexable) {
		const section = sectionOf(config, page);
		if (section === null) continue;
		if (!groups.has(section)) groups.set(section, []);
		groups.get(section).push(page);
	}
	const titles = [...groups.keys()].sort((a, b) => {
		const rank = (title) => (order.includes(title) ? order.indexOf(title) : order.length);
		// Titles are Map keys, so two of them are never equal.
		return rank(a) - rank(b) || (a < b ? -1 : 1);
	});
	const lines = [`# ${config.site_name}`, '', `> ${config.summary}`, ''];
	if (home)
		lines.push(`Home page: [${home.title}](${home.url}). Source code: ${config.repository}.`, '');
	const full = llmsFullLocales(config, pages).map((locale) => {
		const url = absoluteUrl(config, `/${llmsFullFile(locale)}`);
		return `- [Every page in ${locale.hreflang}](${url}): the full text, as Markdown`;
	});
	lines.push('## Full text', '', ...full, '');
	for (const title of titles) {
		lines.push(`## ${title}`, '');
		for (const page of groups.get(title))
			lines.push(`- [${page.title}](${page.url}): ${page.description}`);
		lines.push('');
	}
	return lines.join('\n');
}

const BLOCK_SKIP = new Set([
	'script',
	'style',
	'template',
	'noscript',
	'svg',
	'nav',
	'header',
	'footer',
	'button',
	'form',
	'canvas',
	'select'
]);

/** A block that holds one link and nothing else. */
const LONE_LINK = /^\[[^\]\n]+\]\([^()\s]+\)$/;

function inline(node, page, config) {
	if (node.type === 'text') return node.text;
	if (BLOCK_SKIP.has(node.tag) || isHidden(node)) return '';
	const inner = node.children.map((child) => inline(child, page, config)).join('');
	if (node.tag === 'a' && node.attrs.href) {
		const label = inner.replace(/\s/g, ' ').trim();
		if (!label) return '';
		const resolved = resolveLink(page, node.attrs.href, config);
		if (resolved === null)
			return /^https?:/.test(node.attrs.href) ? `[${label}](${node.attrs.href})` : label;
		const target =
			absoluteUrl(config, resolved.path) + (resolved.fragment ? `#${resolved.fragment}` : '');
		return `[${label}](${target})`;
	}
	if (node.tag === 'code' || node.tag === 'kbd' || node.tag === 'samp')
		return inner.trim() ? `\`${inner.trim()}\`` : '';
	if (node.tag === 'strong' || node.tag === 'b') return inner.trim() ? `**${inner.trim()}**` : '';
	if (node.tag === 'br') return '\n';
	if (node.tag === 'img') return node.attrs.alt ? node.attrs.alt : '';
	return inner;
}

function rawText(node) {
	return node.type === 'text' ? node.text : node.children.map(rawText).join('');
}

function clean(text) {
	return text
		.replace(/[ \t\u00a0]+/g, ' ')
		.replace(/ *\n */g, '\n')
		.trim();
}

/**
 * Converts a page's reading content to Markdown.
 * @param {Readonly<object>} config The validated configuration.
 * @param {object} page A page record.
 * @returns {string} Markdown text.
 */
export function pageMarkdown(config, page) {
	const blocks = [];
	const walk = (node, listDepth) => {
		for (const child of node.children) {
			if (child.type === 'text') {
				const text = clean(child.text);
				if (text) blocks.push(text);
				continue;
			}
			if (BLOCK_SKIP.has(child.tag) || isHidden(child)) continue;
			if (/^h[1-6]$/.test(child.tag)) {
				const text = clean(inline(child, page, config)).replace(/\n/g, ' ');
				if (text) blocks.push(`${'#'.repeat(Number(child.tag[1]))} ${text}`);
			} else if (
				child.tag === 'p' ||
				child.tag === 'figcaption' ||
				child.tag === 'blockquote' ||
				child.tag === 'dt' ||
				child.tag === 'dd'
			) {
				const text = clean(inline(child, page, config));
				if (text)
					blocks.push(child.tag === 'blockquote' ? `> ${text.replace(/\n/g, '\n> ')}` : text);
			} else if (child.tag === 'ul' || child.tag === 'ol') {
				const items = child.children.filter((item) => item.tag === 'li');
				const lines = items
					.map((item, index) => {
						const text = clean(inline(item, page, config)).replace(/\n+/g, ' ');
						return text
							? `${'  '.repeat(listDepth)}${child.tag === 'ol' ? `${index + 1}.` : '-'} ${text}`
							: '';
					})
					.filter(Boolean);
				if (lines.length) blocks.push(lines.join('\n'));
			} else if (child.tag === 'pre') {
				const code = rawText(child).replace(/^\n+|\s+$/g, '');
				if (code) blocks.push(`\`\`\`\n${code}\n\`\`\``);
			} else if (child.tag === 'table') {
				const rows = [];
				const collect = (node) => {
					for (const part of node.children)
						if (part.type === 'element') {
							if (part.tag === 'tr')
								rows.push(
									part.children
										.filter((cell) => cell.tag === 'td' || cell.tag === 'th')
										.map((cell) =>
											clean(inline(cell, page, config))
												.replace(/\n+/g, ' ')
												.replace(/\|/g, '\\|')
										)
								);
							else collect(part);
						}
				};
				collect(child);
				if (rows.length) {
					const width = Math.max(...rows.map((row) => row.length));
					const pad = (row) => [...row, ...Array(width - row.length).fill('')];
					blocks.push(
						[
							`| ${pad(rows[0]).join(' | ')} |`,
							`|${' --- |'.repeat(width)}`,
							...rows.slice(1).map((row) => `| ${pad(row).join(' | ')} |`)
						].join('\n')
					);
				}
			} else {
				walk(child, child.tag === 'li' ? listDepth + 1 : listDepth);
			}
		}
	};
	walk(page.scope, 0);
	// A reference links each of its entries to the same source file: once per page says it.
	const once = blocks.filter((block, i) => !LONE_LINK.test(block) || blocks.indexOf(block) === i);
	return once.join('\n\n');
}

/**
 * The languages the site has pages in.
 * @param {Readonly<object>} config The validated configuration.
 * @param {Array<object>} pages Page records.
 * @returns {object[]} Their locale entries, in the config's order.
 */
export function llmsFullLocales(config, pages) {
	const used = new Set(sitemapPages(pages).map(({ path }) => localeOf(config, path).locale));
	return config.locales.filter((locale) => used.has(locale));
}

/**
 * The file of a language's full text, below the root of its pages.
 * @param {{prefix: string}} locale A locale entry.
 * @returns {string} Such as « fr/llms-full.txt ».
 */
export function llmsFullFile({ prefix }) {
	return `${prefix}/llms-full.txt`.slice(1);
}

/** How the full text writes the start of a link to a page of the site. */
const ROOT_LINK = '](/';

/**
 * Writes the links to the site from its root: the full text holds thousands of
 * them, and the address of the site in each took the room of a long page.
 */
function linksFromRoot({ origin }, markdown) {
	return markdown.replaceAll(`](${origin}/`, ROOT_LINK);
}

/** What the full text of a language says of a list that every language shares. */
function listOf(config, path) {
	const main = config.locales.find(({ code }) => code === config.default_locale);
	return `The list of this page is the same in every language: see ${path} in [${llmsFullFile(main)}](/${llmsFullFile(main)}).`;
}

/**
 * Builds the llms-full.txt of one language.
 * @param {Readonly<object>} config The validated configuration.
 * @param {Array<object>} pages Page records.
 * @param {object} locale The language's locale entry.
 * @returns {string} The Markdown text.
 * @throws {Error} When the text passes llms.full_max_bytes, or a page of llms.full_once is missing.
 */
export function buildLlmsFullTxt(config, pages, locale) {
	const parts = [`# ${config.site_name}`, '', `> ${config.summary}`, ''];
	const repeats = (neutral) =>
		(config.llms.full_leaves_out ?? []).some((path) => neutral.startsWith(`${path}/`));
	const own = sitemapPages(pages).filter(({ path }) => {
		const place = localeOf(config, path);
		return place.locale === locale && !repeats(place.neutral);
	});
	const inDefault = (path) => {
		const place = localeOf(config, path);
		return locale.code !== config.default_locale &&
			(config.llms.full_once ?? []).includes(place.neutral)
			? place.neutral
			: null;
	};
	for (const page of own) {
		const once = inDefault(page.path);
		if (once !== null && !pages.some(({ path }) => path === once))
			throw new Error(`site-seo llms.full_once: ${once} has no page in ${config.default_locale}`);
		parts.push(
			'---',
			'',
			`Source: ${page.url}`,
			'',
			`Title: ${page.title}`,
			'',
			once === null ? linksFromRoot(config, pageMarkdown(config, page)) : listOf(config, once),
			''
		);
	}
	// Said only when it is true: a text without such a link has nothing to explain.
	if (parts.some((part) => part.includes(ROOT_LINK)))
		parts.splice(3, 0, '', `A link that starts with / is on ${config.origin}.`);
	const text = parts.join('\n');
	const bytes = Buffer.byteLength(text, 'utf8');
	if (bytes > config.llms.full_max_bytes)
		throw new Error(
			`site-seo ${llmsFullFile(locale)}: ${bytes} bytes is over llms.full_max_bytes (${config.llms.full_max_bytes})`
		);
	return text;
}
