// tools/test/mutation/tools/build/lib/dictionaries.js

/**
 * ==============================================================================
 * MODULE: Dictionary Builder Fixtures
 * DESCRIPTION:
 * The repository paths the builder reads, the synthetic inputs, the loaded tool
 * and the readers of what it wrote.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import path from 'node:path';

import repoPaths from '../../../../../lib/repo-paths.cjs';
import { load, memoryFs } from './load-module.js';

const ROOT = repoPaths.REPO_ROOT;

const TOOL_REL = repoPaths.rel('tools.build', 'generators/build-dictionaries.cjs');

const DATA = repoPaths.abs('dictionary.package', 'catalog/common');

const OUT = path.join(DATA, 'dictionaries');

const SOURCES = path.join(OUT, 'sources.json');

const CHARSET = path.join(DATA, 'charset.txt');

const CONSTANTS = path.join(DATA, 'constants.toml');

const AV = repoPaths.abs('tools.ci', 'security/windows-exe-av-surface.json');
const typedAsIs = (language) =>
	repoPaths.abs('dictionary.package', `catalog/languages/${language}/typed_as_is.txt`);
const LISTED = repoPaths.abs('dictionary.package', 'catalog/languages/words_sources.json');
const FR_TYPED = typedAsIs('french');
const EN_TYPED = typedAsIs('english');

const sha256 = (text) => crypto.createHash('sha256').update(text).digest('hex');

// Charset order is deliberately not alphabetical.
const CHARSET_TEXT = [
	'# comment line',
	'',
	'b B b',
	'a A a',
	'é É e',
	'e E e',
	'c C c',
	'd D d',
	'à À a',
	'z Z z',
	''
].join('\n');

/**
 * Loads the builder over an in-memory tree.
 * @param {Object<string,string>} files Extra files.
 * @param {object} [options] Loader options.
 * @returns {object} The loaded tool with its filesystem.
 */
function builder(files = {}, options = {}) {
	const fs = memoryFs({ [CHARSET]: CHARSET_TEXT, ...files });
	const tool = load('generators/build-dictionaries.cjs', {
		modules: { fs },
		expose: ['frenchWords', 'englishWords', 'renderDictionary', 'option', 'main'],
		...options
	});
	return { ...tool, fs };
}

const charsetOf = (tool) => tool.exports.readCharset();

const SOURCE = { title: 'T', spdx: 'S-1', attribution: 'By A' };

/**
 * Constants with every threshold, overridable per test.
 * @param {object} [build] [build] overrides.
 * @returns {object} Parsed constants.
 */
const constantsOf = (build = {}) => ({
	build: {
		completion_bucket_length: 2,
		frequent_min_zipf10: 20,
		accent_min_zipf10: 30,
		accent_margin_zipf10: 10,
		completion_vocabulary_size: 100,
		completion_min_length: 3,
		completion_min_zipf10: 25,
		...build
	}
});

/**
 * Renders a word table.
 * @param {[string, number][]} entries Words.
 * @param {object} [constants] Constants.
 * @returns {string} File text.
 */
function render(entries, constants = constantsOf()) {
	const tool = builder();
	return tool.internals.renderDictionary(
		'xx',
		new Map(entries),
		{ ...SOURCE, path: 'out/xx.txt' },
		charsetOf(tool),
		constants
	);
}

/**
 * The lines of one section of a dictionary.
 * @param {string} text File text.
 * @param {string} name Section name.
 * @returns {string[]} Its lines.
 */
function section(text, name) {
	const lines = text.split('\n');
	const from = lines.indexOf(`@${name}`) + 1;
	const to = lines.findIndex((line, i) => i >= from && line.startsWith('@'));
	return lines.slice(from, to);
}

const CONSTANTS_TOML = [
	'[build]',
	'completion_bucket_length = 2',
	'frequent_min_zipf10 = 20',
	'accent_min_zipf10 = 30',
	'accent_margin_zipf10 = 10',
	'completion_vocabulary_size = 100',
	'completion_min_length = 3',
	'completion_min_zipf10 = 25'
].join('\n');

const EN_WORDS = path.join(ROOT, repoPaths.expand('{corpus}/w.txt'));

const EN_COUNTS = path.join(ROOT, repoPaths.expand('{corpus}/c.txt'));

const LEXIQUE = '1_Mot\t11_FreqOrtho\ndé\t100\nbadword\t100\n';

const EN_TXT = path.join(ROOT, 'out/en.txt');

const FR_TXT = path.join(ROOT, 'out/fr.txt');

const WORDS = 'ab\ncab\nBadz\n';

const COUNTS = 'ab 1\ncab 1\n';

/**
 * The full input tree of a run.
 * @param {object[]} dictionaries sources.json entries.
 * @param {Object<string,string>} [extra] Extra files.
 * @returns {Object<string,string>} Files.
 */
function tree(dictionaries, extra = {}) {
	return {
		[CONSTANTS]: CONSTANTS_TOML,
		[SOURCES]: JSON.stringify({ dictionaries }),
		[AV]: JSON.stringify({ bundle: { forbidden: { k: '^BAD' } } }),
		[EN_WORDS]: WORDS,
		[EN_COUNTS]: COUNTS,
		'/lex': LEXIQUE,
		[LISTED]: JSON.stringify({ dictionaries: [] }),
		[FR_TYPED]: '# none\n',
		[EN_TYPED]: '# none\n',
		...extra
	};
}

const english = (pins = [sha256(WORDS), sha256(COUNTS)]) => ({
	language: 'en',
	path: 'out/en.txt',
	...SOURCE,
	inputs: [
		{ path: '{corpus}/w.txt', sha256: pins[0] },
		{ path: '{corpus}/c.txt', sha256: pins[1] }
	]
});

const french = (output, pin = sha256(LEXIQUE)) => ({
	language: 'fr',
	path: 'out/fr.txt',
	...SOURCE,
	inputs: [{ sha256: pin }],
	...(output === undefined ? {} : { output: { sha256: output } })
});

export {
	ROOT,
	TOOL_REL,
	SOURCES,
	CHARSET,
	AV,
	sha256,
	CHARSET_TEXT,
	builder,
	charsetOf,
	constantsOf,
	render,
	section,
	LEXIQUE,
	EN_TXT,
	EN_TYPED,
	FR_TXT,
	WORDS,
	COUNTS,
	tree,
	english,
	french
};
