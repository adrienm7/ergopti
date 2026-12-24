// tools/test/test-site-learn-content.cjs

/**
 * ==============================================================================
 * MODULE: Site Learn Content Gate
 * DESCRIPTION:
 * The site's Learn section (articles, glossary terms, posts, layouts) is Markdown with
 * YAML front-matter that the site renders and turns into JSON-LD. Its contract
 * is the README of the content folder; this gate enforces it (the checker is
 * lib/learn-content-check.cjs) so a page cannot ship without a plain summary, a source, a review date, or with a link, a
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
 *    `::demo{name="…"}` or `::figure{…}` line name something that exists.
 * 5. An article's second-level headings are questions ending with `?`.
 * 6. No page types a date; a post names the repository files and phrases
 *    (`history`) the build dates it from, and each phrase is in its file.
 * 7. A translation follows its English page (lib/learn-translation-check.cjs):
 *    same links, figures and quotations, no fact of its own, and written after
 *    the last change of the English words. Every English page has one.
 * 8. Each entry of demo-drawings.json names a demo and pages that exist.
 * 9. The checker itself refuses each broken fixture and accepts a valid one.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');

const repoPaths = require('../lib/repo-paths.cjs');
const { measuredLayouts } = require('../codegen/codegen-site-layout-metrics.cjs');
const { KINDS, checkFile, splitFrontMatter } = require('./lib/learn-content-check.cjs');
const { addressedWords } = require('../lib/french-voice.cjs');
const { WRITTEN_ALONE, checkTranslation, printOf } = require('./lib/learn-translation-check.cjs');

const ROOT = path.join(repoPaths.REPO_ROOT, repoPaths.rel('site.learn'));

/** Reads one JSON registry of the content folder. */
function readJson(name) {
	return JSON.parse(fs.readFileSync(path.join(ROOT, name), 'utf8'));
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

/** The locale the others are translated from. */
const SOURCE_LOCALE = 'en';

/** The English pages a locale has no translation of. */
function untranslated(files, locale) {
	const id = (file) => `${file.kind}/${file.name}`;
	const written = new Set(files.filter((file) => file.locale === locale).map(id));
	return files
		.filter((file) => file.locale === SOURCE_LOCALE && !written.has(id(file)))
		.map((file) => `${locale}/${id(file)}: the English page has no translation`);
}

/** Whether a page was written for its own language, with its own facts. */
const isWrittenAlone = (text) => splitFrontMatter(text).data.translates === WRITTEN_ALONE;

/** A file with the English page it translates, when it is a translation. */
function withEnglish(files, file) {
	if (file.locale === SOURCE_LOCALE || isWrittenAlone(file.text)) return file;
	const english = files.find(
		(other) =>
			other.locale === SOURCE_LOCALE && other.kind === file.kind && other.name === file.name
	);
	assert.ok(english, `${file.locale}/${file.kind}/${file.name} translates no English page`);
	return { ...file, english: english.text };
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

/** The registries and slugs one locale's files are checked against. */
function knownFor(files, locale, today) {
	const slugs = Object.fromEntries(Object.keys(KINDS).map((kind) => [kind, new Set()]));
	for (const file of files)
		if (file.locale === locale) slugs[file.kind].add(file.name.replace(/\.md$/, ''));
	const pages = new Set(Object.keys(readJson('pages.json')).filter((key) => !key.startsWith('$')));
	const demos = new Set(Object.keys(readJson('demos.json')).filter((key) => !key.startsWith('$')));
	const figures = new Map(
		Object.entries(readJson('figures.json'))
			.filter(([key]) => !key.startsWith('$'))
			.map(([key, { options }]) => [key, options])
	);
	const dataKeys = new Set(Object.keys(readJson('data-keys.json').keys));
	const planned = readJson('planned.json');
	const selection = JSON.parse(
		fs.readFileSync(
			repoPaths.abs('site', 'content/data/catalog/layout_metrics_selection.json'),
			'utf8'
		)
	);
	const measured = {
		measured: new Set(measuredLayouts(selection)),
		languages: new Set(selection.corpora.map((id) => id.split('_')[0]))
	};
	const written = { slugs, planned: plannedSets(planned) };
	return { ...written, ...measured, pages, demos, figures, dataKeys, today, readRepoFile };
}

/** The checker refuses each broken fixture and accepts a valid one. */
function selfTest(today) {
	const known = {
		planned: plannedSets({ glossary: ['scissor'] }),
		readRepoFile: (rel) => (rel === 'notes/a.md' ? 'The topic starts here.' : null),
		slugs: {
			articles: new Set(['what-is-x']),
			glossary: new Set(['roll', 'sfb']),
			posts: new Set(),
			layouts: new Set(['qwerty'])
		},
		languages: new Set(['en', 'fr']),
		measured: new Set(['qwerty']),
		pages: new Set(['lab']),
		demos: new Set(['sfb-highlighter']),
		figures: new Map([['changes', ['printed', 'active']]]),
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
	assert.deepEqual(
		checkFile(term(valid, '::figure{name="changes" printed="a" active="b"}\n'), known),
		[]
	);
	refuses(valid, '::figure{name="nope"}\n', 'unknown figure nope');
	refuses(valid, '::figure{name="changes" printed="a"}\n', 'figure changes takes');
	refuses(valid, '::figure changes\n', 'malformed figure line');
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
		`${valid}\nhistory:\n  - path: notes/a.md\n    text: topic`,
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
	const layout = (front) => ({
		kind: 'layouts',
		locale: 'en',
		name: 'qwerty.md',
		text: `---\n${front}\n---\nBody.\n`
	});
	const sheet = valid
		.replace('type: term', 'type: layout')
		.replace('slug: sfb', 'slug: qwerty')
		.replace('demo: sfb-highlighter\n', 'layout: QWERTY\nmade_for: [en]\nmeasured: qwerty\n');
	assert.deepEqual(checkFile(layout(sheet), known), []);
	const unmeasured = sheet.replace('measured: qwerty', 'measured: none');
	assert.deepEqual(checkFile(layout(unmeasured), known), []);
	for (const [from, to, expected] of [
		['measured: qwerty\n', '', 'missing measured'],
		['measured: qwerty', 'measured: nope', 'measured nope is not in'],
		['made_for: [en]', 'made_for: [xx]', 'made_for is not a list']
	])
		assert.ok(
			checkFile(layout(sheet.replace(from, to)), known).some((p) => p.includes(expected)),
			expected
		);
	const history = (file, text) => `\nhistory:\n  - path: ${file}\n    text: ${text}`;
	assert.deepEqual(
		checkFile(post(`${history('notes/a.md', 'topic starts')}\nchangelog: ["2.1"]`), known),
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
	postRefuses(history('notes/nope.md', 'topic'), 'names no repository file');
	postRefuses(history('notes/a.md', 'absent phrase'), 'text is not in notes/a.md');
	postRefuses(
		`${history('notes/a.md', 'topic')}\nchangelog: [two]`,
		'changelog is not a list of versions'
	);
	assert.ok(checkFile(article('About X'), known).some((p) => p.includes('is not a question')));
}

/** The checker holds a French page written on its own to every rule of a page and of French. */
function writtenAloneSelfTest(today) {
	const text = [
		'---',
		'type: article',
		'slug: que-est-un-roulement',
		'locale: fr',
		`translates: ${WRITTEN_ALONE}`,
		'title: Que veut dire roulement ?',
		'summary: Deux touches tapées en un seul geste.',
		'description: Ce que veut dire un roulement au clavier, avec un exemple sur AZERTY.',
		'sources:',
		'  - title: Une source',
		'    url: https://example.org/a',
		`    accessed: ${today}`,
		`last_reviewed: ${today}`,
		'---',
		'Le doigt se pose, puis le suivant.',
		''
	].join('\n');
	const known = {
		slugs: { articles: new Set(['que-est-un-roulement']), glossary: new Set(), posts: new Set() },
		planned: plannedSets({}),
		pages: new Set(),
		demos: new Set(),
		figures: new Map(),
		dataKeys: new Set(),
		today,
		readRepoFile: () => null
	};
	const problems = (changed, kind = 'articles') =>
		checkFile({ kind, locale: 'fr', name: 'que-est-un-roulement.md', text: changed }, known);
	assert.deepEqual(problems(text), []);
	assert.match(problems(text.replace(/sources:[\s\S]*?last/, 'last')).join(), /missing sources/);
	assert.match(problems(text.replace('Le doigt', 'Votre doigt')).join(), /addresses the reader/);
	assert.match(
		problems(text.replace('type: article', 'type: term'), 'glossary').join(),
		/is for an article/
	);
}

/** The checker refuses each broken translation of a page and accepts a faithful one. */
function translationSelfTest() {
	const english = [
		'---',
		'type: term',
		'title: Roll',
		'summary: Two keys in 5 ms.',
		'---',
		'See [a roll](term:roll), 1,500 of them. It says "a fast roll of keys".',
		'',
		'## Why?',
		''
	].join('\n');
	const print = printOf(splitFrontMatter(english));
	const french = [
		'---',
		'type: term',
		'locale: fr',
		`translates: '${print}'`,
		'title: Roulement',
		'summary: Deux touches en 5 ms.',
		'---',
		'Voir [un roulement](term:roll) : 1 500 en tout. Il dit « un roulement rapide »{en: a fast roll of keys}, et <span lang="en">fast</span>.',
		'',
		'## Pourquoi ?',
		''
	].join('\n');
	const problems = (text, source = english) =>
		checkTranslation(splitFrontMatter(source), splitFrontMatter(text));
	assert.deepEqual(problems(french), []);
	const refuses = (from, to, expected) => {
		const found = problems(french.replace(from, to));
		assert.ok(
			found.some((problem) => problem.includes(expected)),
			`expected "${expected}" in ${JSON.stringify(found)}`
		);
	};
	refuses(
		'title:',
		'last_reviewed: 2026-01-02\ntitle:',
		'last_reviewed belongs to the English page'
	);
	refuses(
		'(term:roll)',
		'(term:layer)',
		'links differ from the English page: « term:roll » is lost'
	);
	refuses('1 500', '1 600', 'figures lost: 1500');
	refuses('5 ms', 'cinq ms', 'figures lost: 5');
	refuses('a fast roll', 'a quick roll', '« a quick roll of keys » is not in the English page');
	refuses('>fast<', '>quick<', '« quick » is not in the English page');
	refuses('Il dit', `Il dit ${'encore '.repeat(20)}`, 'a sentence of ');
	refuses('Voir', 'Voir votre', '« votre » addresses the reader');
	refuses('{en: a fast roll of keys}', '', 'the quotation « a fast roll of keys »');
	refuses('## Pourquoi ?', '### Pourquoi ?', 'headings differ');
	refuses('Pourquoi ?', 'Pourquoi?', 'a double sign without its space');
	refuses('Il dit', "Voilà ce qu'il dit", 'a straight apostrophe');
	refuses('(term:roll) :', '(term:roll):', 'a colon without its space');
	assert.deepEqual(addressedWords('Chez soi, assez tôt, un rendez-vous et le nez.'), []);
	assert.deepEqual(addressedWords('Que voulez-vous taper ?'), ['voulez-vous']);
	assert.deepEqual(addressedWords('Tapez vos mots : tu verras.'), ['vos', 'tu', 'Tapez']);
	assert.match(
		problems(french, english.replace('all', 'every').replace('Two', 'Three'))[0],
		/has changed/
	);
}

/** Whether the site serves the section in every language; until then its translation may be partial. */
async function isPublished() {
	const file = path.join(repoPaths.abs('site.lib'), 'i18n/languages.js');
	return (await import(pathToFileURL(file).href)).isTranslated('/learn');
}

/** The entries of demo-drawings.json that name a demo or a page that does not exist. */
function drawingProblems(files) {
	const demos = readJson('demos.json');
	const slugs = new Set(files.map((file) => file.name.replace(/\.md$/, '')));
	return Object.entries(readJson('demo-drawings.json'))
		.filter(([demo]) => !demo.startsWith('$'))
		.flatMap(([demo, pages]) => [
			...(Object.hasOwn(demos, demo) ? [] : [`unknown demo ${demo}`]),
			...(pages.default ? [] : [`${demo} has no default drawing`]),
			...Object.keys(pages)
				.filter((page) => page !== 'default' && !slugs.has(page))
				.map((page) => `${demo} names the unknown page ${page}`)
		])
		.map((problem) => `demo-drawings.json: ${problem}`);
}

async function main() {
	const published = await isPublished();
	const today = new Date().toISOString().slice(0, 10);
	selfTest(today);
	translationSelfTest();
	writtenAloneSelfTest(today);
	const files = collect();
	const failures = [];
	const locales = new Set(files.map((file) => file.locale));
	for (const locale of locales) {
		// A translation links to the pages of its source: untranslated() reports a missing one once.
		const known = knownFor(files, SOURCE_LOCALE, today);
		if (locale !== SOURCE_LOCALE && published) failures.push(...untranslated(files, locale));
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
			for (const problem of checkFile(withEnglish(files, file), known))
				failures.push(`${locale}/${file.kind}/${file.name}: ${problem}`);
		}
	}
	failures.push(...drawingProblems(files));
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
		process.exitCode = 1;
		return;
	}
	console.log(
		`Learn content: ${files.length} files valid, the checker refuses every broken fixture.`
	);
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
