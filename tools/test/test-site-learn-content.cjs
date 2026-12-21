// tools/test/test-site-learn-content.cjs

/**
 * ==============================================================================
 * MODULE: Site Learn Content Gate
 * DESCRIPTION:
 * The site's Learn section (articles, glossary terms, posts) is Markdown with
 * YAML front-matter that the site renders and turns into JSON-LD. Its contract
 * is the README of the content folder; this gate enforces it so a page cannot
 * ship without a plain summary, a source, a review date, or with a link, a
 * demo hook or a data key that resolves to nothing.
 *
 * WHAT IS CHECKED, for every Markdown file under <locale>/<kind>/:
 * 1. The front-matter parses, `type` matches the folder, `slug` the file name
 *    and `locale` the locale folder; every required key is present.
 * 2. `summary` is plain text of at most 320 characters (a term's ends with a
 *    period), `description` at most 160 characters.
 * 3. `sources` lists at least one https URL with a title and an access date;
 *    `last_reviewed` and every `accessed` are real dates, not in the future.
 * 4. `related_terms`, `related`, `pages`, `demo` and every body link
 *    (`term:`, `article:`, `post:`, `page:`), `{{data:…}}` key and
 *    `::demo{name="…"}` line name something that exists.
 * 5. An article's second-level headings are questions ending with `?`.
 * 6. No page types a date; a post names the repository files and phrases
 *    (`history`) the build dates it from, and each phrase is in its file.
 * 7. The checker itself refuses each broken fixture and accepts a valid one.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const YAML = require('yaml');

const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = path.join(repoPaths.REPO_ROOT, repoPaths.rel('site.learn'));

// The folder of each content type, and the link scheme naming it.
const KINDS = { articles: 'article', glossary: 'term', posts: 'post' };
const SCHEME_KIND = { article: 'articles', term: 'glossary', post: 'posts' };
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
const REQUIRED_TERM = ['term', 'category'];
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

/** Reads one JSON registry of the content folder. */
function readJson(name) {
	return JSON.parse(fs.readFileSync(path.join(ROOT, name), 'utf8'));
}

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

/**
 * Checks one content file.
 * @param {object} file `{kind, locale, name, text}`.
 * @param {object} known `{slugs: {articles, glossary, posts}, pages, demos, dataKeys, today}`.
 * @returns {string[]} The problems found, empty when the file is valid.
 */
function checkFile(file, known) {
	const problems = [];
	let data;
	let body;
	try {
		({ data, body } = splitFrontMatter(file.text));
	} catch (error) {
		return [error.message];
	}
	const type = KINDS[file.kind];
	const required = type === 'term' ? REQUIRED.concat(REQUIRED_TERM) : REQUIRED;
	for (const key of required) {
		if (data[key] === undefined || data[key] === null || data[key] === '') {
			problems.push(`missing ${key}`);
		}
	}
	if (data.type !== undefined && data.type !== type)
		problems.push(`type ${data.type} in ${file.kind}/`);
	const slug = file.name.replace(/\.md$/, '');
	if (!SLUG.test(slug)) problems.push(`file name ${file.name} is not a slug`);
	if (data.slug !== undefined && data.slug !== slug)
		problems.push(`slug ${data.slug} is not the file name`);
	if (data.locale !== undefined && data.locale !== file.locale)
		problems.push(`locale ${data.locale} in ${file.locale}/`);
	for (const key of ['title', 'summary', 'description']) {
		if (data[key] !== undefined && typeof data[key] !== 'string')
			problems.push(`${key} is not a string`);
	}
	if (typeof data.summary === 'string') {
		if (data.summary.length > SUMMARY_MAX) problems.push(`summary over ${SUMMARY_MAX} characters`);
		if (/[*_`[\]]|\]\(/.test(data.summary)) problems.push('summary holds Markdown');
		if (type === 'term' && !/\.$/.test(data.summary.trim()))
			problems.push('a term summary is a sentence ending with a period');
	}
	if (
		typeof data.description === 'string' &&
		(data.description.length < DESCRIPTION_MIN || data.description.length > DESCRIPTION_MAX)
	) {
		problems.push(`description not ${DESCRIPTION_MIN}–${DESCRIPTION_MAX} characters`);
	}
	if (typeof data.title === 'string') {
		const min = type === 'term' ? 1 : TITLE_MIN;
		if (data.title.length < min || data.title.length > TITLE_MAX) {
			problems.push(`title not ${min}–${TITLE_MAX} characters`);
		}
	}
	if (data.last_reviewed !== undefined && !isPastDate(String(data.last_reviewed), known.today)) {
		problems.push(`last_reviewed ${data.last_reviewed} is not a past YYYY-MM-DD date`);
	}
	if (data.sources !== undefined) {
		if (!Array.isArray(data.sources) || data.sources.length === 0)
			problems.push('sources is not a non-empty list');
		else {
			data.sources.forEach((source, index) => {
				if (!source || typeof source.title !== 'string' || !source.title)
					problems.push(`source ${index + 1} has no title`);
				if (!source || typeof source.url !== 'string' || !/^https:\/\/\S+$/.test(source.url)) {
					problems.push(`source ${index + 1} has no https url`);
				}
				if (!source || !isPastDate(String(source.accessed), known.today)) {
					problems.push(`source ${index + 1} has no past accessed date`);
				}
			});
		}
	}
	if (type === 'term') {
		if (data.category !== undefined && !TERM_CATEGORIES.has(data.category))
			problems.push(`unknown category ${data.category}`);
		if (
			data.aliases !== undefined &&
			!(Array.isArray(data.aliases) && data.aliases.every((a) => typeof a === 'string'))
		) {
			problems.push('aliases is not a list of strings');
		}
		if (data.demo !== undefined && !known.demos.has(data.demo))
			problems.push(`unknown demo ${data.demo}`);
	}
	for (const key of DATE_KEYS) {
		if (data[key] !== undefined)
			problems.push(`${key} is a typed date; dates come from the Git history at build`);
	}
	if (type === 'post') {
		if (!Array.isArray(data.history) || data.history.length === 0)
			problems.push('a post needs a history list');
		else {
			data.history.forEach((entry, index) => {
				const text =
					entry && typeof entry.path === 'string' ? known.readRepoFile(entry.path) : null;
				if (text === null) problems.push(`history ${index + 1} names no repository file`);
				else if (
					!entry ||
					typeof entry.text !== 'string' ||
					!entry.text ||
					!text.includes(entry.text)
				) {
					problems.push(`history ${index + 1} text is not in ${entry.path}`);
				}
			});
		}
		if (data.changelog !== undefined) {
			if (
				!Array.isArray(data.changelog) ||
				!data.changelog.every((v) => /^\d+\.\d+(?:\.\d+)?$/.test(String(v)))
			) {
				problems.push('changelog is not a list of versions');
			}
		}
	} else if (data.history !== undefined || data.changelog !== undefined) {
		problems.push('only a post has a history or a changelog list');
	}
	for (const term of data.related_terms ?? []) {
		if (!linkable(known, 'glossary', term)) problems.push(`related term ${term} does not exist`);
	}
	if (type === 'term' && Array.isArray(data.related_terms) && data.related_terms.includes(slug)) {
		problems.push('a term lists itself as related');
	}
	for (const reference of data.related ?? []) {
		const [scheme, target] = String(reference).split(':');
		const kind = SCHEME_KIND[scheme];
		if (!kind || kind === 'glossary' || !linkable(known, kind, target))
			problems.push(`related ${reference} does not exist`);
	}
	for (const page of data.pages ?? []) {
		if (!known.pages.has(page)) problems.push(`unknown page ${page}`);
	}
	if (typeof body === 'string') {
		for (const [, scheme, target] of body.matchAll(/\]\((term|article|post|page):([^)\s#]*)/g)) {
			const exists =
				scheme === 'page' ? known.pages.has(target) : linkable(known, SCHEME_KIND[scheme], target);
			if (!exists) problems.push(`link ${scheme}:${target} does not exist`);
		}
		for (const [, key] of body.matchAll(/\{\{data:([^}]*)\}\}/g)) {
			if (!known.dataKeys.has(key)) problems.push(`data key ${key} is not in data-keys.json`);
		}
		for (const [line] of body.matchAll(/^::demo.*$/gm)) {
			const name = /^::demo\{name="([^"]+)"\}$/.exec(line.trim());
			if (!name) problems.push(`malformed demo line ${line}`);
			else if (!known.demos.has(name[1])) problems.push(`unknown demo ${name[1]}`);
		}
		if (type === 'article') {
			for (const [, heading] of body.matchAll(/^## (.+)$/gm)) {
				if (!heading.trim().endsWith('?')) problems.push(`heading "${heading}" is not a question`);
			}
		}
		if (/^# /m.test(body))
			problems.push('the body has a first-level heading; the title is the page heading');
	}
	return problems;
}

/** Every content file of the folder, grouped for the checks. */
function collect() {
	const files = [];
	for (const locale of fs.readdirSync(ROOT, { withFileTypes: true })) {
		if (!locale.isDirectory()) continue;
		for (const kind of Object.keys(KINDS)) {
			const folder = path.join(ROOT, locale.name, kind);
			if (!fs.existsSync(folder)) continue;
			for (const name of fs.readdirSync(folder).sort()) {
				const full = path.join(folder, name);
				assert.ok(name.endsWith('.md'), `${full} is not a Markdown file`);
				files.push({
					kind,
					locale: locale.name,
					name,
					text: fs.readFileSync(full, 'utf8').replace(/\r\n/g, '\n')
				});
			}
		}
	}
	return files;
}

/**
 * Reads a repository file by its repository-relative path.
 * @param {string} rel The path.
 * @returns {string|null} Its text, or null when it is not a file of the repository.
 */
function readRepoFile(rel) {
	const full = path.resolve(repoPaths.REPO_ROOT, rel);
	if (
		!full.startsWith(repoPaths.REPO_ROOT + path.sep) ||
		!fs.existsSync(full) ||
		!fs.statSync(full).isFile()
	)
		return null;
	return fs.readFileSync(full, 'utf8');
}

/** The planned slugs of planned.json as sets, per content folder. */
function plannedSets(planned) {
	return Object.fromEntries(Object.keys(KINDS).map((kind) => [kind, new Set(planned[kind] ?? [])]));
}

/** True when a slug is written or planned in one content folder. */
function linkable(known, kind, slug) {
	return known.slugs[kind].has(slug) || known.planned[kind].has(slug);
}

/** The registries and slugs one locale's files are checked against. */
function knownFor(files, locale, today) {
	const slugs = { articles: new Set(), glossary: new Set(), posts: new Set() };
	for (const file of files)
		if (file.locale === locale) slugs[file.kind].add(file.name.replace(/\.md$/, ''));
	const pages = new Set(Object.keys(readJson('pages.json')).filter((key) => !key.startsWith('$')));
	const demos = new Set(Object.keys(readJson('demos.json')).filter((key) => !key.startsWith('$')));
	const dataKeys = new Set(Object.keys(readJson('data-keys.json').keys));
	const planned = readJson('planned.json');
	return { slugs, planned: plannedSets(planned), pages, demos, dataKeys, today, readRepoFile };
}

/** The checker refuses each broken fixture and accepts a valid one. */
function selfTest(today) {
	const known = {
		planned: plannedSets({ glossary: ['scissor'] }),
		readRepoFile: (rel) => (rel === 'docs/a.md' ? 'The topic starts here.' : null),
		slugs: {
			articles: new Set(['what-is-x']),
			glossary: new Set(['roll', 'sfb']),
			posts: new Set()
		},
		pages: new Set(['lab']),
		demos: new Set(['sfb-highlighter']),
		dataKeys: new Set(['ergopti.sfb']),
		today
	};
	const term = (front, body = 'Detail.\n') => ({
		kind: 'glossary',
		locale: 'en',
		name: 'sfb.md',
		text: `---\n${front}\n---\n${body}`
	});
	const valid = [
		'type: term',
		'slug: sfb',
		'locale: en',
		'title: Same-finger bigram (SFB)',
		'term: Same-finger bigram',
		'aliases: [SFB]',
		'category: metrics',
		'demo: sfb-highlighter',
		'summary: Two consecutive keys typed by the same finger.',
		'description: What a same-finger bigram is, with an example on a QWERTY keyboard.',
		'related_terms: [roll]',
		'related: ["article:what-is-x"]',
		'sources:',
		'  - title: A source',
		'    url: https://example.org/a',
		'    accessed: 2026-01-02',
		'last_reviewed: 2026-01-02'
	].join('\n');
	assert.deepEqual(
		checkFile(
			term(valid, 'See [rolls](term:roll), {{data:ergopti.sfb}} and [Lab](page:lab).\n'),
			known
		),
		[]
	);
	const refuses = (front, body, expected) => {
		const problems = checkFile(term(front, body), known);
		assert.ok(
			problems.some((p) => p.includes(expected)),
			`expected "${expected}" in ${JSON.stringify(problems)}`
		);
	};
	refuses(
		valid.replace(
			'sources:\n  - title: A source\n    url: https://example.org/a\n    accessed: 2026-01-02\n',
			''
		),
		'x\n',
		'missing sources'
	);
	refuses(valid.replace('https://example.org/a', 'http://example.org/a'), 'x\n', 'no https url');
	refuses(
		valid.replace('    accessed: 2026-01-02', '    accessed: 2999-01-02'),
		'x\n',
		'no past accessed date'
	);
	refuses(
		valid.replace('last_reviewed: 2026-01-02', 'last_reviewed: 2026-02-30'),
		'x\n',
		'last_reviewed'
	);
	refuses(valid.replace('same finger.', 'same finger'), 'x\n', 'ending with a period');
	refuses(valid.replace('slug: sfb', 'slug: other'), 'x\n', 'is not the file name');
	refuses(
		valid.replace('related_terms: [roll]', 'related_terms: [nope]'),
		'x\n',
		'related term nope'
	);
	refuses(valid.replace('article:what-is-x', 'article:nope'), 'x\n', 'related article:nope');
	refuses(valid.replace('demo: sfb-highlighter', 'demo: nope'), 'x\n', 'unknown demo nope');
	refuses(valid.replace('category: metrics', 'category: nope'), 'x\n', 'unknown category');
	refuses(valid, 'See [x](term:nope).\n', 'link term:nope');
	assert.deepEqual(checkFile(term(valid, 'A planned [scissor](term:scissor).\n'), known), []);
	refuses(valid, 'See [x](page:nope).\n', 'link page:nope');
	refuses(valid, '{{data:nope}}\n', 'data key nope');
	refuses(valid, '::demo{name="nope"}\n', 'unknown demo nope');
	refuses(valid, '::demo nope\n', 'malformed demo line');
	refuses(valid, '# Title\n', 'first-level heading');
	refuses(
		valid.replace(
			'What a same-finger bigram is, with an example on a QWERTY keyboard.',
			'Too short.'
		),
		'x\n',
		'description not'
	);
	refuses(
		valid.replace('title: Same-finger bigram (SFB)', `title: ${'x'.repeat(66)}`),
		'x\n',
		'title not'
	);
	refuses('type: term\nslug: [', 'x\n', 'Flow sequence');
	assert.deepEqual(
		checkFile({ kind: 'glossary', locale: 'en', name: 'sfb.md', text: 'no front-matter' }, known),
		['no front-matter block between --- lines at the top']
	);
	const article = (heading) => ({
		kind: 'articles',
		locale: 'en',
		name: 'what-is-x.md',
		text: `---\n${valid
			.replace('type: term', 'type: article')
			.replace('slug: sfb', 'slug: what-is-x')
			.replace('demo: sfb-highlighter\n', '')
			.replace('related: ["article:what-is-x"]\n', '')}\n---\n## ${heading}\n`
	});
	assert.deepEqual(checkFile(article('What is X?'), known), []);
	refuses(`${valid}\npublished: 2026-01-02`, 'x\n', 'published is a typed date');
	refuses(
		`${valid}\nhistory:\n  - path: docs/a.md\n    text: topic`,
		'x\n',
		'only a post has a history'
	);
	const post = (extra) => ({
		kind: 'posts',
		locale: 'en',
		name: 'a-post.md',
		text: `---\n${valid
			.replace('type: term', 'type: post')
			.replace('slug: sfb', 'slug: a-post')
			.replace('demo: sfb-highlighter\n', '')
			.replace('related: ["article:what-is-x"]\n', '')}${extra}\n---\nBody.\n`
	});
	const history = (file, text) => `\nhistory:\n  - path: ${file}\n    text: ${text}`;
	assert.deepEqual(
		checkFile(post(`${history('docs/a.md', 'topic starts')}\nchangelog: ["2.1"]`), known),
		[]
	);
	const postRefuses = (extra, expected) => {
		const problems = checkFile(post(extra), known);
		assert.ok(
			problems.some((p) => p.includes(expected)),
			`expected "${expected}" in ${JSON.stringify(problems)}`
		);
	};
	postRefuses('', 'a post needs a history list');
	postRefuses(history('docs/nope.md', 'topic'), 'names no repository file');
	postRefuses(history('docs/a.md', 'absent phrase'), 'text is not in docs/a.md');
	postRefuses(
		`${history('docs/a.md', 'topic')}\nchangelog: [two]`,
		'changelog is not a list of versions'
	);
	assert.ok(checkFile(article('About X'), known).some((p) => p.includes('is not a question')));
}

function main() {
	const today = new Date().toISOString().slice(0, 10);
	selfTest(today);
	const files = collect();
	const failures = [];
	const locales = new Set(files.map((file) => file.locale));
	for (const locale of locales) {
		const known = knownFor(files, locale, today);
		assert.ok(
			fs.existsSync(path.join(ROOT, locale, 'glossary-set.json')),
			`${locale}/glossary-set.json is missing`
		);
		for (const kind of Object.keys(KINDS)) {
			for (const slug of known.planned[kind]) {
				if (known.slugs[kind].has(slug))
					failures.push(`planned.json: ${kind} ${slug} is written; remove it from the plan`);
			}
		}
		for (const file of files.filter((f) => f.locale === locale)) {
			for (const problem of checkFile(file, known))
				failures.push(`${locale}/${file.kind}/${file.name}: ${problem}`);
		}
	}
	const dataKeys = readJson('data-keys.json').keys;
	for (const [key, entry] of Object.entries(dataKeys)) {
		if (
			!entry ||
			typeof entry.description !== 'string' ||
			!['pending', 'generated'].includes(entry.status)
		) {
			failures.push(
				`data-keys.json: ${key} needs a description and a status of pending or generated`
			);
		}
	}
	if (failures.length > 0) {
		console.error(failures.join('\n'));
		process.exit(1);
	}
	console.log(
		`Learn content: ${files.length} files valid, the checker refuses every broken fixture.`
	);
}

if (require.main === module) main();

module.exports = { checkFile, splitFrontMatter };
