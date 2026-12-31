// tools/test/lib/learn-content-check.cjs

/**
 * ==============================================================================
 * MODULE: Learn Content Checker
 * DESCRIPTION:
 * Judges one Markdown file of the site's Learn section (article, glossary term,
 * post or layout) against the contract test-site-learn-content.cjs documents, and
 * returns every problem found. It reads no file: the caller hands it the text
 * and what exists around it, so the gate can feed it broken fixtures.
 * ==============================================================================
 */

'use strict';

const YAML = require('yaml');
const {
	WRITTEN_ALONE,
	checkFrenchPage,
	checkTranslation
} = require('./learn-translation-check.cjs');
const { MAX_WORDS, longSentences } = require('../../lib/text/sentences.cjs');

// =================================
// ======= 1/ Limits of a page =======
// =================================

// The folder of each content type, and the link scheme naming it.
const KINDS = { articles: 'article', glossary: 'term', posts: 'post', layouts: 'layout' };
const SCHEME_KIND = { article: 'articles', term: 'glossary', post: 'posts', layout: 'layouts' };
const TERM_CATEGORIES = new Set([
	'metrics',
	'ergonomics',
	'hardware',
	'operating-systems',
	'input',
	'text-expansion',
	'layouts',
	'typing'
]);
const REQUIRED = [
	'type',
	'slug',
	'locale',
	'title',
	'summary',
	'description',
	'sources',
	'last_reviewed'
];
/** What a page needs besides, by its type. */
const REQUIRED_OF = { term: ['term', 'category'], layout: ['layout', 'made_for', 'measured'] };
/** `measured` of a layout our analyzer's keyboard cannot type, whose page says why. */
const UNMEASURED = 'none';
const SUMMARY_MAX = 320;
// Typed dates: a post's date is computed at build from the Git history of its
// `history` entries and the changelog, so no page may spell one.
const DATE_KEYS = ['published', 'date', 'date_published', 'datePublished', 'updated', 'modified'];
const DESCRIPTION_MIN = 50;
const DESCRIPTION_MAX = 160;
// The page title of an article or a post (a term's page adds the glossary's name).
const TITLE_MIN = 10;
const TITLE_MAX = 65;
const SLUG = /^[a-z0-9]+(?:-[a-z0-9]+)*$/;
const DATE = /^\d{4}-\d{2}-\d{2}$/;
// A release a post names in `changelog`: « 2.1 » or « 2.1.0 ».
const VERSION = /^\d+\.\d+(?:\.\d+)?$/;

// ===========================
// ======= 2/ Readers =======
// ===========================

/**
 * Splits a Markdown file into its parsed front-matter and its body.
 * @param {string} text The file's content.
 * @returns {{data: object, body: string}}
 */
function splitFrontMatter(text) {
	const match = /^---\n([\s\S]*?)\n---\n([\s\S]*)$/.exec(text);
	if (!match) throw new Error('no front-matter block between --- lines at the top');
	const data = YAML.parse(match[1], { schema: 'core' });
	if (!data || typeof data !== 'object' || Array.isArray(data)) {
		throw new Error('the front-matter is not a mapping');
	}
	return { data, body: match[2] };
}

/** True for a real calendar date written YYYY-MM-DD, not after today. */
function isPastDate(value, today) {
	if (typeof value !== 'string' || !DATE.test(value)) return false;
	const date = new Date(`${value}T00:00:00Z`);
	return (
		!Number.isNaN(date.getTime()) && date.toISOString().slice(0, 10) === value && value <= today
	);
}

/** True when a slug is written or planned in one content folder. */
function linkable(known, kind, slug) {
	return known.slugs[kind].has(slug) || known.planned[kind].has(slug);
}

/**
 * True when the value was given and is not a list of matching items.
 * @param {any} value The front-matter value.
 * @param {(item: any) => boolean} accepts Judges one item.
 * @returns {boolean} Whether it is present and wrong.
 */
function isBadList(value, accepts) {
	return value !== undefined && !(Array.isArray(value) && value.every(accepts));
}

// ================================
// ======= 3/ Front matter =======
// ================================

/** Problems of the keys that say what the file is and where it sits. */
function identityProblems(data, { file, type, slug }) {
	const problems = [];
	const required = REQUIRED.concat(REQUIRED_OF[type] ?? []);
	for (const key of required)
		if (data[key] === undefined || data[key] === null || data[key] === '')
			problems.push(`missing ${key}`);
	if (data.type !== undefined && data.type !== type)
		problems.push(`type ${data.type} in ${file.kind}/`);
	if (!SLUG.test(slug)) problems.push(`file name ${file.name} is not a slug`);
	if (data.slug !== undefined && data.slug !== slug)
		problems.push(`slug ${data.slug} is not the file name`);
	if (data.locale !== undefined && data.locale !== file.locale)
		problems.push(`locale ${data.locale} in ${file.locale}/`);
	return problems;
}

/** Problems of a text that is present but outside its length bounds. */
function lengthProblems(data, key, min, max) {
	const text = data[key];
	if (typeof text !== 'string' || (text.length >= min && text.length <= max)) return [];
	return [`${key} not ${min}–${max} characters`];
}

/** Problems of the title, the summary and the description. */
function textProblems(data, { type }) {
	const problems = [];
	for (const key of ['title', 'summary', 'description'])
		if (data[key] !== undefined && typeof data[key] !== 'string')
			problems.push(`${key} is not a string`);
	if (typeof data.summary === 'string') {
		if (data.summary.length > SUMMARY_MAX) problems.push(`summary over ${SUMMARY_MAX} characters`);
		if (/[*_`[\]]|\]\(/.test(data.summary)) problems.push('summary holds Markdown');
		if (type === 'term' && !/\.$/.test(data.summary.trim()))
			problems.push('a term summary is a sentence ending with a period');
		for (const { words, start } of longSentences(data.summary))
			problems.push(`summary: a sentence of ${words} words, over ${MAX_WORDS}: « ${start}… »`);
	}
	return problems.concat(
		lengthProblems(data, 'description', DESCRIPTION_MIN, DESCRIPTION_MAX),
		lengthProblems(data, 'title', type === 'term' ? 1 : TITLE_MIN, TITLE_MAX)
	);
}

/** Problems of one entry of `sources`. */
function sourceProblems(source, number, today) {
	const { title, url, accessed } = source ?? {};
	const problems = [];
	if (typeof title !== 'string' || !title) problems.push(`source ${number} has no title`);
	if (typeof url !== 'string' || !/^https:\/\/\S+$/.test(url))
		problems.push(`source ${number} has no https url`);
	if (!isPastDate(String(accessed), today))
		problems.push(`source ${number} has no past accessed date`);
	return problems;
}

/** Problems of the review date, the sources and any date typed by hand. */
function evidenceProblems(data, { known }) {
	const problems = [];
	if (data.last_reviewed !== undefined && !isPastDate(String(data.last_reviewed), known.today))
		problems.push(`last_reviewed ${data.last_reviewed} is not a past YYYY-MM-DD date`);
	if (data.sources !== undefined) {
		if (!Array.isArray(data.sources) || data.sources.length === 0)
			problems.push('sources is not a non-empty list');
		else
			data.sources.forEach((source, index) =>
				problems.push(...sourceProblems(source, index + 1, known.today))
			);
	}
	for (const key of DATE_KEYS)
		if (data[key] !== undefined)
			problems.push(`${key} is a typed date; dates come from the Git history at build`);
	return problems;
}

/** Problems of the keys only a glossary term has. */
function termProblems(data, { type, known }) {
	if (type !== 'term') return [];
	const problems = [];
	if (data.category !== undefined && !TERM_CATEGORIES.has(data.category))
		problems.push(`unknown category ${data.category}`);
	if (isBadList(data.aliases, (alias) => typeof alias === 'string'))
		problems.push('aliases is not a list of strings');
	if (data.demo !== undefined && !known.demos.has(data.demo))
		problems.push(`unknown demo ${data.demo}`);
	return problems;
}

/** The problem of one `history` entry, null when its phrase is in its file. */
function historyEntryProblem(entry, number, known) {
	const { path, text, removed } = entry ?? {};
	const content = typeof path === 'string' ? known.readRepoFile(path) : null;
	// The build reads a removed file in the Git history, and stops when no commit held the phrase.
	if (removed === true && content === null && typeof path === 'string' && text) return null;
	if (removed !== undefined) return `history ${number} says ${path} is removed`;
	if (content === null) return `history ${number} names no repository file`;
	if (typeof text !== 'string' || !text || !content.includes(text))
		return `history ${number} text is not in ${path}`;
	return null;
}

/** Problems of the two lists that date a post, which no other page may have. */
function postProblems(data, { type, known }) {
	if (type !== 'post')
		return data.history !== undefined || data.changelog !== undefined
			? ['only a post has a history or a changelog list']
			: [];
	const problems = [];
	if (!Array.isArray(data.history) || data.history.length === 0)
		problems.push('a post needs a history list');
	else
		problems.push(
			...data.history
				.map((entry, index) => historyEntryProblem(entry, index + 1, known))
				.filter((problem) => problem !== null)
		);
	if (isBadList(data.changelog, (version) => VERSION.test(String(version))))
		problems.push('changelog is not a list of versions');
	return problems;
}

/** Problems of the keys only a layout's page has. */
function layoutProblems(data, { type, known }) {
	if (type !== 'layout') return [];
	const problems = [];
	if (isBadList(data.made_for, (language) => known.languages.has(language)))
		problems.push('made_for is not a list of languages the measures cover');
	const measurable = data.measured === UNMEASURED || known.measured.has(data.measured);
	if (data.measured !== undefined && !measurable)
		problems.push(`measured ${data.measured} is not in layout_metrics_selection.json`);
	return problems;
}

/** Problems of the terms, pages and articles the front matter names. */
function relationProblems(data, { type, slug, known }) {
	const problems = [];
	for (const term of data.related_terms ?? [])
		if (!linkable(known, 'glossary', term)) problems.push(`related term ${term} does not exist`);
	if (type === 'term' && Array.isArray(data.related_terms) && data.related_terms.includes(slug))
		problems.push('a term lists itself as related');
	for (const reference of data.related ?? []) {
		const [scheme, target] = String(reference).split(':');
		const kind = SCHEME_KIND[scheme];
		if (!kind || kind === 'glossary' || !linkable(known, kind, target))
			problems.push(`related ${reference} does not exist`);
	}
	for (const page of data.pages ?? [])
		if (!known.pages.has(page)) problems.push(`unknown page ${page}`);
	return problems;
}

// ========================
// ======= 4/ Body =======
// ========================

/** Problems of one line that draws a keyboard: its name and exactly the options it takes. */
function figureProblems(line, known) {
	const attributes = /^::figure\{((?:\w+="[^"]+" ?)+)\}$/.exec(line.trim());
	if (!attributes) return [`malformed figure line ${line}`];
	const given = new Map(
		[...attributes[1].matchAll(/(\w+)="([^"]+)"/g)].map(([, key, value]) => [key, value])
	);
	const name = given.get('name');
	const options = known.figures.get(name);
	if (!options) return [`unknown figure ${name}`];
	given.delete('name');
	const same = given.size === options.length && options.every((option) => given.has(option));
	return same ? [] : [`figure ${name} takes ${options.join(', ')}`];
}

/** Problems of the lines of one kind that only name what they show. */
function namedLineProblems(body, kind, names) {
	const problems = [];
	for (const [line] of body.matchAll(new RegExp(`^::${kind}(?![a-z]).*$`, 'gm'))) {
		const name = new RegExp(`^::${kind}\\{name="([^"]+)"\\}$`).exec(line.trim());
		if (!name) problems.push(`malformed ${kind} line ${line}`);
		else if (!names.has(name[1])) problems.push(`unknown ${kind} ${name[1]}`);
	}
	return problems;
}

/** Problems of the links, data keys, demo, file and figure lines of the body. */
function bodyReferenceProblems(body, known) {
	const problems = [];
	for (const [, scheme, target] of body.matchAll(
		/\]\((term|article|post|layout|page):([^)\s#]*)/g
	)) {
		const exists =
			scheme === 'page' ? known.pages.has(target) : linkable(known, SCHEME_KIND[scheme], target);
		if (!exists) problems.push(`link ${scheme}:${target} does not exist`);
	}
	for (const [, key] of body.matchAll(/\{\{data:([^}]*)\}\}/g))
		if (!known.dataKeys.has(key)) problems.push(`data key ${key} is not in data-keys.json`);
	problems.push(...namedLineProblems(body, 'demo', known.demos));
	problems.push(...namedLineProblems(body, 'file', known.shownFiles));
	for (const [line] of body.matchAll(/^::figure.*$/gm))
		problems.push(...figureProblems(line, known));
	return problems;
}

/** Problems of the headings: an article asks questions, the title is the page's own. */
function headingProblems(body, type) {
	const problems = [];
	if (type === 'article')
		// A reworded heading keeps its published anchor in {#…}, which nobody reads.
		for (const [, heading] of body.matchAll(/^## (.+?)(?: \{#[a-z0-9-]+\})?$/gm))
			if (!heading.trim().endsWith('?')) problems.push(`heading "${heading}" is not a question`);
	if (/^# /m.test(body))
		problems.push('the body has a first-level heading; the title is the page heading');
	return problems;
}

// ===========================
// ======= 5/ Checker =======
// ===========================

/** Problems of a page written for its own language: only an article may be, in another than English. */
function writtenAloneProblems(data, { type, file }) {
	if (data.translates !== WRITTEN_ALONE) return [];
	return type === 'article' && file.locale !== 'en'
		? []
		: [`translates: ${WRITTEN_ALONE} is for an article written in another language than English`];
}

/** The front-matter checks, in the order their problems are listed. */
const FRONT_MATTER_CHECKS = [
	identityProblems,
	writtenAloneProblems,
	textProblems,
	evidenceProblems,
	termProblems,
	postProblems,
	layoutProblems,
	relationProblems
];

/**
 * Checks one content file.
 * @param {object} file `{kind, locale, name, text, english}`; `english` is the text of the English
 *   page a translation follows, whose facts complete it.
 * @param {object} known `{slugs, planned, pages, demos, shownFiles, figures, dataKeys, languages, measured,
 *   today, readRepoFile}`: the slugs written and planned per content folder, the registries, today's date and the reader
 *   of a repository file.
 * @returns {string[]} The problems found, empty when the file is valid.
 */
function checkFile(file, known) {
	let parts;
	try {
		parts = splitFrontMatter(file.text);
	} catch (error) {
		return [error.message];
	}
	const { body } = parts;
	const english = file.english === undefined ? null : splitFrontMatter(file.english);
	const data = { ...english?.data, ...parts.data };
	const type = KINDS[file.kind];
	const context = { file, type, slug: file.name.replace(/\.md$/, ''), known };
	return [
		...FRONT_MATTER_CHECKS.flatMap((check) => check(data, context)),
		...bodyReferenceProblems(body, known),
		...headingProblems(body, type),
		...(english ? checkTranslation(english, parts) : checkFrenchPage(parts))
	];
}

module.exports = { KINDS, checkFile, splitFrontMatter };
