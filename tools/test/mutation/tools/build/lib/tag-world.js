// tools/test/mutation/tools/build/lib/tag-world.js

/**
 * ==============================================================================
 * MODULE: Hotstring Conflict Tagger Test World
 * DESCRIPTION:
 * The in-memory catalogue and word lists the tagger suites load the tool over.
 * ==============================================================================
 */

import path from 'node:path';

import wordLists from '../../../../../lib/hotstrings/hotstring-word-lists.cjs';
import repoPaths from '../../../../../lib/repo-paths.cjs';
import { load, memoryFs } from './load-module.js';

const ROOT = repoPaths.REPO_ROOT;
const SHARED = repoPaths.abs('ergoptia.shared');
const LOCALES = path.join(SHARED, 'core/i18n/data/locale_names.json');
const MANIFEST = repoPaths.abs('ergoptia.catalog', 'settings/manifest.toml');
const REGISTRY = repoPaths.abs('layouts.registry');
const CAT = path.join(ROOT, 'cat');
const PACKS = path.join(ROOT, 'packs');
const WORD_SOURCES = path.join(ROOT, 'words.json');

/**
 * A word list without a file.
 * @param {string[]} words Folded words.
 * @param {object} [extra] forms, common, frequency.
 * @returns {object} Lookups.
 */
function listOf(words, extra = {}) {
	const set = new Set(words);
	return { ...wordLists.lookups(set, extra.forms), dictionary: set, ...extra };
}
const FORMS = {
	endings: ["'s"],
	punctuation: [','],
	words: [],
	kept: { "mp'": 'masked' },
	same_word: { google: 'the company' }
};

/**
 * Loads the tagger over an in-memory tree.
 * @param {object} [world] files, dirs, lists and loader options.
 * @returns {object} The loaded tool with its filesystem.
 */
function tagger({ files = {}, dirs = {}, lists = {}, ...options } = {}) {
	const fs = memoryFs(files);
	for (const [dir, names] of Object.entries(dirs)) fs.dirs.set(dir, names);
	const tool = load('generators/tag-hotstring-conflicts.cjs', {
		modules: {
			fs,
			'../../lib/hotstrings/hotstring-catalogue.cjs': {
				COMMON_DIR: CAT,
				packDir: (id) => path.join(PACKS, id)
			},
			'../../lib/hotstrings/hotstring-word-lists.cjs': {
				...wordLists,
				SOURCES: WORD_SOURCES,
				readWordList: (source) => lists[source.language]
			}
		},
		expose: [
			'knownLanguages',
			'loadWordLists',
			'hasPrefix',
			'caseCanBeWord',
			'matchesWord',
			'replacesCommonWord',
			'renderConflicts'
		],
		...options
	});
	return { ...tool, fs };
}

const LANGS = new Set(['de', 'en', 'fr']);
const EN = new Map([['en', listOf(['diner'])]]);

export {
	ROOT,
	LOCALES,
	MANIFEST,
	REGISTRY,
	CAT,
	PACKS,
	WORD_SOURCES,
	listOf,
	FORMS,
	tagger,
	LANGS,
	EN
};
