// apps/site/src/web/lib/server/learn.server.js

/**
 * ==============================================================================
 * MODULE: Learn Content Reader
 * DESCRIPTION:
 * Turns the Markdown of content/learn into the pages of the Learn section at
 * build time: the front-matter, the body as HTML with the site's own links and
 * generated values, the table of contents and the related pages. The folder's
 * README is the contract; test-site-learn-content.cjs holds the files to it.
 *
 * FEATURES & RATIONALE:
 * 1. A link to a page that is only planned renders as plain text, a value no
 *    generator emits yet as a visible « pending » mark: never a dead link or
 *    an invented number.
 * 2. A demo hook renders nothing until the page can run it.
 * ==============================================================================
 */

import { Marked } from 'marked';
import YAML from 'yaml';
import { resolve as address } from '$app/paths';
import history from '../../content/data/_history/site_history.json';
import glossarySet from '../../content/learn/en/glossary-set.json';
import pages from '../../content/learn/pages.json';
import { translator } from '../i18n/index.js';
import { dataValue, requiredValue } from './data.server.js';

const { t, number } = translator();
const files = import.meta.glob('../../content/learn/en/*/*.md', {
	query: '?raw',
	import: 'default',
	eager: true
});

/** The URL prefix of each content folder. */
const PREFIX = { articles: '/learn', glossary: '/learn/glossary', posts: '/learn/blog' };
/** The content folder each link scheme names. */
const FOLDER = { article: 'articles', term: 'glossary', post: 'posts' };
const WORDS_PER_MINUTE = 220;
const FRONT_MATTER = /^---\n([\s\S]*?)\n---\n([\s\S]*)$/;
const DEMO_LINE = /^::demo\{name="[^"]+"\}$/gm;
const DATA_VALUE = /\{\{data:([^}]+)\}\}/g;
/** The release stage of the app after the name of a system, with the blank between them. */
const STAGE_VALUE = /\s*\{\{data:(platforms\.[^}]+\.badge)\}\}/g;

const entries = new Map(
	Object.entries(files).map(([file, text]) => {
		const [folder, name] = file.split('/').slice(-2);
		const match = FRONT_MATTER.exec(text);
		if (!match) throw new Error(`learn: ${file} has no front-matter`);
		const slug = name.replace(/\.md$/, '');
		const data = YAML.parse(match[1], { schema: 'core' });
		return [
			`${folder}/${slug}`,
			{ folder, slug, data, body: match[2], href: `${PREFIX[folder]}/${slug}` }
		];
	})
);

/**
 * The page a `scheme:slug` reference names.
 * @param {string} reference Such as `term:layer` or `page:lab`.
 * @returns {{href: string, title: string}|null} Null when the page is not written yet.
 */
function resolve(reference) {
	const [scheme, slug] = reference.split(':');
	if (scheme === 'page') return { href: pages[slug].route, title: pages[slug].title };
	const entry = entries.get(`${FOLDER[scheme]}/${slug}`);
	return entry ? { href: entry.href, title: entry.data.term ?? entry.data.title } : null;
}

/** `## Title {#anchor}`: a heading reworded after its address was published keeps it. */
const KEPT_ANCHOR = /^(.*?) \{#([a-z0-9-]+)\}$/;

/**
 * The anchor of a heading.
 * @param {string} text The heading's plain text.
 * @returns {string} Lowercase words joined by hyphens.
 */
function anchor(text) {
	return text
		.toLowerCase()
		.normalize('NFD')
		.replace(/[\u0300-\u036f]/g, '')
		.replace(/[^a-z0-9]+/g, '-')
		.replace(/^-|-$/g, '');
}

/** A generated value as the page prints it. */
function printValue(key) {
	const value = dataValue(key);
	if (value === undefined) return `<mark>${t('learn.pending')}</mark>`;
	return typeof value === 'number' ? number(value) : value;
}

/** A release stage in brackets after the name of its system, and nothing once stable. */
function printStage(key) {
	const stage = requiredValue(key);
	return stage && ` (${t(`stages.${stage}`)})`;
}

/**
 * Render a body.
 * @param {string} source The Markdown.
 * @returns {{html: string, contents: {id: string, text: string}[]}} The HTML and its sections.
 */
function render(source) {
	const contents = [];
	let tables = 0;
	const marked = new Marked({
		renderer: {
			heading({ tokens, depth, text }) {
				const [, title, kept] = text.match(KEPT_ANCHOR) ?? [null, text, null];
				const id = kept ?? anchor(title);
				const html = this.parser.parseInline(tokens).replace(KEPT_ANCHOR, '$1');
				if (depth === 2) contents.push({ id, text: title });
				return `<h${depth} id="${id}">${html}</h${depth}>\n`;
			},
			link({ href, tokens }) {
				const label = this.parser.parseInline(tokens);
				if (/^https?:/.test(href)) return `<a href="${href}" rel="external">${label}</a>`;
				if (href.startsWith('#')) return `<a href="${href}">${label}</a>`;
				const page = resolve(href);
				return page ? `<a href="${address(page.href)}">${label}</a>` : label;
			},
			table(token) {
				const cells = (row, tag, scope) =>
					row
						.map((cell, i) => {
							const name = tag === 'td' && i === 0 ? 'th scope="row"' : `${tag}${scope}`;
							return `<${name}>${this.parser.parseInline(cell.tokens)}</${name.split(' ')[0]}>`;
						})
						.join('');
				const body = token.rows.map((row) => `<tr>${cells(row, 'td', '')}</tr>`).join('');
				return `<div class="scroll" role="region" tabindex="0" aria-label="${t('learn.table', { count: ++tables })}"><table><thead><tr>${cells(token.header, 'th', ' scope="col"')}</tr></thead><tbody>${body}</tbody></table></div>\n`;
			}
		}
	});
	const text = source
		.replace(DEMO_LINE, '')
		.replace(STAGE_VALUE, (_, key) => printStage(key))
		.replace(DATA_VALUE, (_, key) => printValue(key));
	return { html: marked.parse(text), contents };
}

/**
 * The slugs of a content folder.
 * @param {'articles'|'glossary'|'posts'} folder The folder.
 * @returns {string[]} The slugs, sorted.
 */
export function slugs(folder) {
	return [...entries.values()]
		.filter((entry) => entry.folder === folder)
		.map((entry) => entry.slug)
		.sort();
}

export { glossarySet };

/** The day a post was first written, from the Git history; undefined for the other pages. */
function publishedOn(folder, slug) {
	if (folder !== 'posts') return undefined;
	const post = history.posts[`en/${slug}`];
	if (!post) throw new Error(`learn: no publication date for the post ${slug}`);
	return post.published.slice(0, 10);
}

/**
 * The card of a page: what a list shows of it.
 * @param {string} folder The content folder.
 * @param {string} slug The page.
 * @returns {{href: string, title: string, summary: string, published?: string, category?: string, aliases: string[]}} The card.
 */
export function card(folder, slug) {
	const { href, data } = entries.get(`${folder}/${slug}`);
	return {
		href,
		title: data.term ?? data.title,
		summary: data.summary,
		category: data.category,
		aliases: data.aliases ?? [],
		published: publishedOn(folder, slug)
	};
}

/**
 * Every post, newest first; posts of one day in alphabetical order.
 * @returns {ReturnType<typeof card>[]} The cards.
 */
export function posts() {
	return slugs('posts')
		.map((slug) => card('posts', slug))
		.sort((a, b) => b.published.localeCompare(a.published) || a.title.localeCompare(b.title, 'en'));
}

/**
 * Everything a content page shows.
 * @param {string} folder The content folder.
 * @param {string} slug The page.
 * @returns {object|null} Null when there is no such page.
 */
export function readPage(folder, slug) {
	const entry = entries.get(`${folder}/${slug}`);
	if (!entry) return null;
	const { data, body, href } = entry;
	return {
		href,
		folder,
		title: data.term ?? data.title,
		pageTitle: data.title,
		aliases: data.aliases ?? [],
		published: publishedOn(folder, slug),
		summary: data.summary,
		description: data.description,
		reviewed: data.last_reviewed,
		sources: data.sources,
		minutes: Math.max(1, Math.round(body.split(/\s+/).length / WORDS_PER_MINUTE)),
		terms: (data.related_terms ?? []).map((term) => resolve(`term:${term}`)).filter(Boolean),
		related: (data.related ?? []).map(resolve).filter(Boolean),
		...render(body)
	};
}
