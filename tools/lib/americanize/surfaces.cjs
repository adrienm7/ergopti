// tools/lib/americanize/surfaces.cjs

/**
 * ==============================================================================
 * MODULE: American English Codemod, Surfaces
 * DESCRIPTION:
 * Which files the codemod reads, and what each one may hold: data another version
 * reads, tests that follow the code, texts of a language.
 *
 * FEATURES & RATIONALE:
 * 1. Every exception comes from {tools.lint}/american-english.toml, with its reason.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { list } = require('../american-english.cjs');
const { gitPaths } = require('../host/git-paths.cjs');
const { readText } = require('../quality/literal-ratchet.cjs');
const repoPaths = require('../repo-paths.cjs');
const { isLeftOut, patternsOf } = require('../../lint/check-american-english.cjs');

const MAX_BYTES = 2 * 1024 * 1024;

const matches = (patterns, file) => patterns.some((pattern) => pattern.test(file));
const HELD_BY = patternsOf(list.names.held_by);
const FOLLOWS = patternsOf(list.names.follows);
const FILES_KEPT = patternsOf(list.names.files_kept);
const KEPT = new Set(Object.keys(list.names.kept));
const HISTORY = repoPaths.manifest.history.map((glob) => patternsOf({ [glob]: 'history' })[0]);

const isLocale = (file) => /\/locales\/[^/]+\.json$|\/strings\.json$/.test(file);
const isProduct = (file) =>
	!matches(FOLLOWS, file) && !/(?:^|\/)tests?\/|_test\.|\.test\./.test(file);

/** Files kept as they are that tests compare with the code of today: they hold its names. */
const COMPARED = patternsOf({
	'{tools.test}/fixtures/**': 'planted',
	'**/_shared/tests/corpus/**': 'vectors'
});

/**
 * The tracked texts a rewrite may touch (no generated file, copy, history or
 * exception), and those it leaves alone that hold names of the code.
 */
function readTree() {
	const files = gitPaths(repoPaths.REPO_ROOT, ['ls-files', '-z']);
	const texts = new Map();
	const compared = new Map();
	for (const file of files) {
		const isCompared = matches(COMPARED, file);
		if ((isLeftOut(file) && !isCompared) || matches(HISTORY, file)) continue;
		const status = fs.lstatSync(path.join(repoPaths.REPO_ROOT, file), { throwIfNoEntry: false });
		if (!status?.isFile() || status.size > MAX_BYTES) continue;
		const text = readText(file);
		if (text !== null) (isCompared ? compared : texts).set(file, text);
	}
	return { files, texts, compared };
}

const DATA = /\.(?:json|toml|ya?ml|sql|tsv|csv|txt|html|css|svelte|xml)$/;
const isCode = (file) => !DATA.test(file) && !file.endsWith('.md');
/** A comment repeats what the code says: a part of another kind holds it. */
const isText = ({ kind }) => kind !== 'comment';

module.exports = {
	DATA,
	FILES_KEPT,
	FOLLOWS,
	HELD_BY,
	HISTORY,
	KEPT,
	isCode,
	isLocale,
	isProduct,
	isText,
	matches,
	readTree
};
