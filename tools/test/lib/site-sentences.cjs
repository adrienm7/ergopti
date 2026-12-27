// tools/test/lib/site-sentences.cjs

/**
 * ==============================================================================
 * MODULE: Sentences Of The Site's Texts
 * DESCRIPTION:
 * Finds the sentences of 30 words or more in the files the site's pages are written
 * in, as the last judge of the site finds them in the built pages (lib/site-reading).
 * That judge runs at the end of a complete run: on 2026-12-27 six long sentences had
 * been on dev for days, each run stopped there, and no hook had said a word.
 *
 * FEATURES & RATIONALE:
 * 1. The texts, not the pages: a second in the hook, where a built site takes minutes.
 * 2. A text whose page is judged and one no page shows yet are held to the same rule,
 *    so a new page starts right.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('#paths');
const { gitPaths } = require('../../lib/host/git-paths.cjs');
const { MAX_SENTENCE_WORDS } = require('../browser/site-reading.cjs');

/**
 * The two catalogues of the site, its comparisons and its legal pages. The articles are
 * left out: the judge reads none, and they were written before the rule.
 */
const FOLDERS = ['lib/i18n/locales', 'content/compare', 'content/legal'].map((folder) =>
	repoPaths.rel('site', folder)
);
/** The document one legal page shows. */
const DOCUMENTS = [repoPaths.rel('docs', 'network-connections.md')];

/** The sentences of a text, cut where the judge cuts them. */
const sentencesOf = (text) =>
	text
		// A value put in when the page is built stands for one word.
		.replace(/\{[^}]*\}/g, 'X')
		.replace(/<[^>]+>/g, '')
		.replace(/\s+/g, ' ')
		.trim()
		.split(/(?<=[.!?…])\s+(?=[«"“A-ZÀ-ÖØ-Þ0-9])/);

/** How many words a sentence holds: what has no letter and no digit is none. */
const wordsOf = (sentence) =>
	sentence.split(' ').filter((word) => /[\p{L}\p{N}]/u.test(word)).length;

/** The keys whose text is for the developers. */
const COMMENTS = new Set(['$comment', '_description']);

/** The texts of a JSON file, each with the way to it. */
function* textsOf(value, way = []) {
	if (typeof value === 'string' && !way.some((key) => COMMENTS.has(key)))
		yield [way.join('.'), value];
	else if (value !== null && typeof value === 'object')
		for (const [key, inner] of Object.entries(value)) yield* textsOf(inner, [...way, key]);
}

/** The blocks of a Markdown file as a reader sees them: a paragraph, or one item of a list. */
function* blocksOf(markdown) {
	const text = markdown
		.replace(/<!--[^]*?-->/g, '')
		.replace(/^```[^]*?^```/gm, '')
		.replace(/^#.*$|^\|.*$/gm, '')
		.replace(/!?\[([^\]]*)\]\([^)]*\)/g, '$1')
		.replace(/[`*]/g, '');
	let line = 1;
	for (const block of text.split(/\n\s*\n|\n(?=\s*(?:[-*]|\d+\.)\s)/)) {
		if (block.trim()) yield [`block ${line}`, block.replace(/^\s*(?:-|\d+\.)\s/, '')];
		line++;
	}
}

/**
 * The long sentences of one file.
 * @param {string} file Its path, whose extension says how it is written.
 * @param {string} source Its text.
 * @returns {string[]} Where each is, its number of words and its first ones.
 */
function longSentences(file, source) {
	const texts = file.endsWith('.json') ? textsOf(JSON.parse(source)) : blocksOf(source);
	return [...texts].flatMap(([way, text]) =>
		sentencesOf(text)
			.filter((sentence) => wordsOf(sentence) > MAX_SENTENCE_WORDS)
			.map((sentence) => `${way}: ${wordsOf(sentence)} words « ${sentence.slice(0, 60)}… »`)
	);
}

/** The files of some folders whose name ends as asked, tracked or new. */
function siteFiles(folders, ending) {
	const args = ['ls-files', '-z', '--cached', '--others', '--exclude-standard', '--'];
	return gitPaths(repoPaths.REPO_ROOT, [...args, ...folders]).filter(
		(file) => ending.test(file) && fs.existsSync(path.join(repoPaths.REPO_ROOT, file))
	);
}

/** Every file the pages are written in. */
const siteTexts = () =>
	siteFiles([...FOLDERS, ...DOCUMENTS], /\.(?:json|md)$/).filter(
		(file) => path.basename(file) !== 'README.md'
	);

module.exports = { longSentences, siteFiles, siteTexts };
