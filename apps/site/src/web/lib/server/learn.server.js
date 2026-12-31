// apps/site/src/web/lib/server/learn.server.js

/**
 * ==============================================================================
 * MODULE: Learn Content Reader
 * DESCRIPTION:
 * Turns the Markdown of content/learn into the pages of the Learn section at
 * build time: the front-matter, the body as HTML with the site's own links and
 * generated values, the table of contents and the related pages. The folder's
 * README is the contract; test-site-learn-content.cjs holds the files to it.
 * Every function takes the language of the page it serves.
 *
 * FEATURES & RATIONALE:
 * 1. A link to a page that is only planned renders as plain text, a value no
 *    generator emits yet as a visible « pending » mark: never a dead link or
 *    an invented number.
 * 2. A demo and a figure are drawn at build time (learn-demos.server.js,
 *    learn-figures.server.js), and a file of the repository is printed as it
 *    stands (learn-files.server.js), without a script.
 * 3. A translation holds its words only: its sources, dates and relations are
 *    those of the English page, so the two cannot disagree on a fact. A page that
 *    says `translates: none` was written on its own and keeps its own facts.
 * 4. A page shows no date (maintainer, 2026-12-29): the day a person last checked it, or read
 *    one of its sources, stays in its file.
 * ==============================================================================
 */

import { Marked } from 'marked';
import YAML from 'yaml';
import { resolve as address } from '$app/paths';
import pages from '../../content/learn/pages.json';
import statuses from '../../content/learn/statuses.json';
import { withFrenchSpaces } from '../i18n/core.js';
import { translator } from '../i18n/index.js';
import { DEFAULT_LANGUAGE, inLanguage } from '../i18n/languages.js';
import { dataDigits, dataValue, isPercentage, requiredValue } from './data.server.js';
import { learnDemo } from './learn-demos.server.js';
import { learnFigure } from './learn-figures.server.js';
import { learnFile } from './learn-files.server.js';
import { tableRenderer } from './markdown-table.server.js';

const files = import.meta.glob('../../content/learn/*/*/*.md', {
	query: '?raw',
	import: 'default',
	eager: true
});
const glossarySets = import.meta.glob('../../content/learn/*/glossary-set.json', {
	import: 'default',
	eager: true
});

/** The URL prefix of each content folder. */
const PREFIX = {
	articles: '/learn',
	glossary: '/learn/glossary',
	layouts: '/learn/layouts'
};
/** The content folder each link scheme names. */
const FOLDER = { article: 'articles', term: 'glossary', layout: 'layouts' };
/** The subjects of the articles and of the glossary, in the order the lists show them. */
export const SUBJECTS = Object.freeze([
	'layouts',
	'ergopti',
	'metrics',
	'typing',
	'ergonomics',
	'text-expansion',
	'input',
	'hardware',
	'operating-systems'
]);
const WORDS_PER_MINUTE = 220;
const FRONT_MATTER = /^---\n([\s\S]*?)\n---\n([\s\S]*)$/;
const DEMO_LINE = /^::demo\{name="([^"]+)"\}$/gm;
const FIGURE_LINE = /^::figure\{.+\}$/gm;
const FILE_LINE = /^::file\{name="([^"]+)"\}$/gm;
/** What `translates` says of a page written for its language rather than from another one. */
const WRITTEN_ALONE = 'none';
/** The original of a quotation, after its translation; the README says how it is written. */
const ORIGINAL = /^\{(en|fr):\s+([\s\S]+?)\}/;
const DATA_VALUE = /\{\{data:([^}]+)\}\}/g;
/** The release stage of the app after the name of a system, with the blank between them. */
const STAGE_VALUE = /\s*\{\{data:(platforms\.[^}]+\.badge)\}\}/g;

/** A text as its language prints it. */
const typeset = (language, text) => (language === 'fr' ? withFrenchSpaces(text) : text);

/** Every file, by « language/folder/slug ». */
const sources = new Map(
	Object.entries(files).map(([file, text]) => {
		const [language, folder, name] = file.split('/').slice(-3);
		const match = FRONT_MATTER.exec(text);
		if (!match) throw new Error(`learn: ${file} has no front-matter`);
		const slug = name.replace(/\.md$/, '');
		const data = YAML.parse(match[1], { schema: 'core' });
		return [
			`${language}/${folder}/${slug}`,
			{ language, folder, slug, data, body: match[2], href: `${PREFIX[folder]}/${slug}` }
		];
	})
);

/**
 * One page, a translation completed with the facts of its English page.
 * @param {string} language The language.
 * @param {string} folder The content folder.
 * @param {string} slug The page.
 * @returns {object|undefined} Nothing when the page is not written in that language.
 */
function entryOf(language, folder, slug) {
	const entry = sources.get(`${language}/${folder}/${slug}`);
	if (!entry || language === DEFAULT_LANGUAGE) return entry;
	if (entry.data.translates === WRITTEN_ALONE)
		return { ...entry, data: typeset(language, entry.data) };
	const { data } = sources.get(`${DEFAULT_LANGUAGE}/${folder}/${slug}`);
	return { ...entry, data: { ...data, ...typeset(language, entry.data) } };
}

/** What a link or a list calls a page: its term, its layout, or its title. */
const nameOf = ({ term, layout, title }) => term ?? layout ?? title;

/**
 * The page a `scheme:slug` reference names.
 * @param {string} language The language of the page that names it.
 * @param {string} reference Such as `term:layer` or `page:lab`.
 * @returns {{href: string, title: string}|null} Null when the page is not written yet.
 */
function resolve(language, reference) {
	const [scheme, slug] = reference.split(':');
	if (scheme === 'page') return { href: pages[slug].route, title: pages[slug].title };
	const entry = entryOf(language, FOLDER[scheme], slug);
	return entry ? { href: entry.href, title: nameOf(entry.data) } : null;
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

/** A generated value as a page of the language prints it. */
function printValue(language, key) {
	const { t, number } = translator(language);
	const value = dataValue(key);
	if (value === undefined) return `<mark>${t('learn.pending')}</mark>`;
	if (typeof value !== 'number') return value;
	const digits = dataDigits(key);
	const printed =
		digits === undefined
			? number(value)
			: number(value, { minimumFractionDigits: digits, maximumFractionDigits: digits });
	return isPercentage(key) ? typeset(language, t('learn.percentage', { value: printed })) : printed;
}

/**
 * What turns « … »{en: …} into a mark that leads to the original, listed at the end of the page.
 * @param {ReturnType<typeof translator>['t']} t The words of the page's language.
 * @param {string[]} quotes Receives the originals, in order.
 * @returns {object} An inline extension of marked. {fr: …} says that the French is the original:
 *   it shows nothing.
 */
function originalMarks(t, quotes) {
	return {
		name: 'original',
		level: 'inline',
		start: (source) => source.search(/\{(?:en|fr):\s/),
		tokenizer(source) {
			const match = ORIGINAL.exec(source);
			return match && { type: 'original', raw: match[0], language: match[1], text: match[2] };
		},
		renderer({ language, text }) {
			if (language !== DEFAULT_LANGUAGE) return '';
			const count = quotes.push(text.replace(/\s+/g, ' '));
			const words = t(count === 1 ? 'learn.quotes.first' : 'learn.quotes.next', { count });
			return ` <a class="original" id="quote-${count}" href="#original-${count}">(${words})</a>`;
		}
	};
}

/** A release stage in brackets after the name of its system, and nothing once stable. */
function printStage(language, key) {
	const stage = requiredValue(key);
	return stage && ` (${statuses[language][stage]})`;
}

/**
 * Render a body.
 * @param {string} language Its language.
 * @param {string} source The Markdown.
 * @param {string} slug The page, which decides what its demos draw.
 * @returns {{html: string, contents: {id: string, text: string}[], quotes: string[]}} The HTML, its
 *   sections and the originals of its translated quotations.
 */
function render(language, source, slug) {
	const { t, number } = translator(language);
	let drawings = 0;
	const nextId = () => `learn-figure-${++drawings}`;
	const contents = [];
	const quotes = [];
	const marked = new Marked({
		extensions: [originalMarks(t, quotes)],
		walkTokens(token) {
			if (token.type === 'text' && !token.tokens) token.text = typeset(language, token.text);
		},
		renderer: {
			heading({ tokens, depth, text }) {
				const [, title, kept] = text.match(KEPT_ANCHOR) ?? [null, text, null];
				const id = kept ?? anchor(title);
				const html = this.parser.parseInline(tokens).replace(KEPT_ANCHOR, '$1');
				if (depth === 2) contents.push({ id, text: typeset(language, title) });
				return `<h${depth} id="${id}">${html}</h${depth}>\n`;
			},
			link({ href, tokens }) {
				const label = this.parser.parseInline(tokens);
				if (/^https?:/.test(href)) return `<a href="${href}" rel="external">${label}</a>`;
				if (href.startsWith('#')) return `<a href="${href}">${label}</a>`;
				const page = resolve(language, href);
				return page
					? `<a href="${address(inLanguage(language, page.href).path)}">${label}</a>`
					: label;
			},
			table: tableRenderer((count) => t('learn.table', { count }))
		}
	});
	const text = source
		.replace(STAGE_VALUE, (_, key) => printStage(language, key))
		.replace(DATA_VALUE, (_, key) => printValue(language, key))
		.replace(FIGURE_LINE, (line) => learnFigure(line, nextId(), { language, t, number }))
		.replace(DEMO_LINE, (_, demo) => learnDemo(demo, slug, { id: nextId(), language, t, number }))
		// Last: what a file says is shown as it is, never read as one of the marks above.
		.replace(FILE_LINE, (_, file) => learnFile(file));
	return { html: marked.parse(text), contents, quotes };
}

/** A term's body, its demo at the end unless the text already places it. */
function withDemo(demo, body) {
	const line = `::demo{name="${demo}"}`;
	return demo === undefined || body.includes(line) ? body : `${body}\n${line}\n`;
}

/**
 * The slugs of a content folder in a language.
 * @param {string} language The language.
 * @param {'articles'|'glossary'|'layouts'} folder The folder.
 * @returns {string[]} The slugs, sorted.
 */
export function slugs(language, folder) {
	return [...sources.values()]
		.filter((entry) => entry.language === language && entry.folder === folder)
		.map((entry) => entry.slug)
		.sort();
}

/**
 * The name and the description of a language's glossary.
 * @param {string} language The language.
 * @returns {{name: string, description: string}} Its words.
 */
export function glossarySet(language) {
	return typeset(language, glossarySets[`../../content/learn/${language}/glossary-set.json`]);
}

/**
 * The card of a page: what a list shows of it.
 * @param {string} language The language.
 * @param {string} folder The content folder.
 * @param {string} slug The page.
 * @returns {{href: string, title: string, summary: string, category?: string, aliases: string[], madeFor?: string[]}} The card.
 *   `madeFor` is a layout's: the languages it was made for.
 */
export function card(language, folder, slug) {
	const { href, data } = entryOf(language, folder, slug);
	return {
		href,
		title: nameOf(data),
		summary: data.summary,
		madeFor: data.made_for,
		category: data.category,
		aliases: data.aliases ?? []
	};
}

/**
 * Every page of a folder, by subject then by title.
 * @param {string} language The language.
 * @param {'articles'|'glossary'} folder The folder.
 * @returns {{id: string, pages: ReturnType<typeof card>[]}[]} The subjects that have a page, in
 *   order.
 * @throws {Error} On a page whose subject is not a listed one.
 */
export function bySubject(language, folder) {
	const pages = slugs(language, folder)
		.map((slug) => card(language, folder, slug))
		.sort((a, b) => a.title.localeCompare(b.title, language));
	const lost = pages.find(({ category }) => !SUBJECTS.includes(category));
	if (lost) throw new Error(`learn: ${lost.title} is in no listed subject`);
	return SUBJECTS.map((id) => ({
		id,
		pages: pages.filter(({ category }) => category === id)
	})).filter((group) => group.pages.length > 0);
}

/**
 * Everything a content page shows.
 * @param {string} language The language.
 * @param {string} folder The content folder.
 * @param {string} slug The page.
 * @returns {object|null} Null when there is no such page.
 */
export function readPage(language, folder, slug) {
	const entry = entryOf(language, folder, slug);
	if (!entry) return null;
	const { data, body, href } = entry;
	return {
		href,
		folder,
		title: nameOf(data),
		pageTitle: data.title,
		madeFor: data.made_for,
		measured: data.measured === 'none' ? undefined : data.measured,
		measuredVersion: data.measured_version,
		aliases: data.aliases ?? [],
		summary: data.summary,
		description: data.description,
		sources: data.sources.map(({ title, url, publisher }) => ({ title, url, publisher })),
		minutes: Math.max(1, Math.round(body.split(/\s+/).length / WORDS_PER_MINUTE)),
		terms: (data.related_terms ?? [])
			.map((term) => resolve(language, `term:${term}`))
			.filter(Boolean),
		related: (data.related ?? []).map((page) => resolve(language, page)).filter(Boolean),
		...render(language, withDemo(data.demo, body), slug)
	};
}
