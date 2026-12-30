// tools/test/test-site-learn-one-collection.cjs

/**
 * ==============================================================================
 * MODULE: Learn Is One Collection Without Dates Check
 *
 * DESCRIPTION:
 * The part « Learn » of the site held blog posts with a date and articles
 * without one, and the difference helped nobody (maintainer, 2026-12-29). This
 * check refuses a second collection of texts, and a date on their pages. The
 * content's own check refuses a dated file, and the SEO gate a date in a built
 * article: this one reads what lies between, the routes and the components.
 *
 * FEATURES & RATIONALE:
 * 1. A language's folder holds the articles, the glossary and the layouts, and
 *    the routes are theirs only.
 * 2. No code that prepares or draws a text names or formats a date.
 * 3. No words of the interface announce a date or a blog, in any language.
 * 4. A planted mistake of each kind is refused.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');

const SITE = repoPaths.abs('site');
const CONTENT = repoPaths.abs('site.learn');
const ROUTES = path.join(SITE, 'routes', '(site)', '[[lang=language]]', 'learn');
const LOCALES = repoPaths.abs('site.lib', 'i18n', 'locales');

/** The kinds of texts, each with its own shape: only the articles are read one after the other. */
const COLLECTIONS = ['articles', 'glossary', 'layouts'];
/** Their addresses: an article stands right under « /learn ». */
const ADDRESSES = ['[slug]', 'glossary', 'layouts'];
/** The code that prepares and draws the texts, besides the routes, and the comparisons of two
 *  layouts, which give no date either (maintainer, 2026-12-30). */
const CODE = [
	'lib/server/learn.server.js',
	'lib/server/reading.server.js',
	'lib/server/head.server.js',
	'routes/(site)/[[lang=language]]/compare/[pair]/+page.server.js',
	'routes/(site)/[[lang=language]]/compare/[pair]/+page.svelte',
	'lib/components/site/Reading.svelte',
	'lib/components/site/Stories.svelte',
	'lib/components/site/SubjectLinks.svelte'
];
/** What it takes to show a date: its element, its format, or one of the fields that hold one. */
const DATE =
	/<time\b|DateTimeFormat|toLocaleDateString|\b(?:last_)?(?:reviewed|updated)\b|\bpublished\b|\baccessed\b|\bdate(?:Published|Modified|Created)\b|\bmodified\b/;
/** Words that announce a date, or a second collection. */
const ANNOUNCED = {
	en: /\bblog\b|\bposts?\b|\bpublished\b|\bupdated\b|\bchecked on\b|\blatest\b/i,
	fr: /\bblog\b|\bbillets?\b|\bpublié|\bmis à jour\b|\brelue? le\b|\bderniers?\b/i
};

/** The folders of a folder, sorted. */
const folders = (dir) =>
	fs
		.readdirSync(dir, { withFileTypes: true })
		.filter((entry) => entry.isDirectory())
		.map((entry) => entry.name)
		.sort();

/** The folders that hold another kind of texts than the known ones. */
const others = (found, known) => found.filter((name) => !known.includes(name));

/** The lines of a source that show a date; what a comment says shows nothing. */
const datedLines = (source) =>
	source
		.replace(/\/\*[\s\S]*?\*\/|<!--[\s\S]*?-->|^\s*\/\/.*$/gm, '')
		.split('\n')
		.filter((line) => DATE.test(line))
		.map((line) => line.trim());

/** The words of a tree of the interface that announce a date or a blog. */
function announced(words, language) {
	if (typeof words === 'string') return ANNOUNCED[language].test(words) ? [words] : [];
	return Object.values(words).flatMap((part) => announced(part, language));
}

assert.deepEqual(others(['articles', 'news', 'glossary'], COLLECTIONS), ['news']);
for (const line of [
	'<time datetime={page.day}>',
	"new Intl.DateTimeFormat(locale, { dateStyle: 'long' })",
	'reviewed: data.last_reviewed,',
	'modified: page.day'
])
	assert.deepEqual(datedLines(`a\n\t${line}`), [line]);
assert.deepEqual(datedLines('/* a published text */ x\n<!-- <time> -->\n// updated'), []);
assert.deepEqual(announced({ a: { b: 'Latest posts' }, c: 'All articles' }, 'en'), [
	'Latest posts'
]);
assert.deepEqual(announced(['Publié le', 'Tous les articles'], 'fr'), ['Publié le']);

const languages = folders(CONTENT).filter((name) => name !== 'drafts');
assert.deepEqual(languages, Object.keys(ANNOUNCED), 'every language is checked');
for (const language of languages) {
	assert.deepEqual(folders(path.join(CONTENT, language)), COLLECTIONS, language);
	const { learn } = JSON.parse(fs.readFileSync(path.join(LOCALES, `${language}.json`), 'utf8'));
	assert.ok(learn.lead, `the words of Learn are read in ${language}`);
	assert.deepEqual(announced(learn, language), [], `${language}.json announces a date or a blog`);
}
assert.deepEqual(folders(ROUTES), ADDRESSES, 'one address for the articles');

const files = [
	...CODE.map((file) => path.join(SITE, file)),
	...fs
		.readdirSync(ROUTES, { recursive: true })
		.filter((name) => /\.(?:js|svelte)$/.test(name))
		.map((name) => path.join(ROUTES, name))
];
assert.ok(files.length > CODE.length + ADDRESSES.length, 'the routes are read');
for (const file of files)
	assert.deepEqual(
		datedLines(fs.readFileSync(file, 'utf8')),
		[],
		`${path.relative(SITE, file)} shows a date`
	);

console.log(`[OK] Learn: one collection of articles, ${files.length} source files without a date.`);
