// tools/build/build-computer-words.cjs

/**
 * ==============================================================================
 * MODULE: Word Files Of The Computers
 * DESCRIPTION:
 * Writes the files a release publishes for the computers: the words of each
 * language, and the licenses of these words, which their authors ask to keep
 * with them.
 *
 * FEATURES & RATIONALE:
 * 1. Each file is compared with the size and the SHA-256 the applications of this
 *    commit know (word_downloads.json). They refuse any other: a release whose
 *    files differ would leave every computer without words, and nobody would be told.
 * 2. The licenses take the name of the words: beside an application, a bare
 *    NOTICE.txt would read as the one of the application.
 *
 * USAGE: node {tools.build}/build-computer-words.cjs <folder>
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/product/products.cjs');
const { digestOf, packedWords } = require('../lib/published-words.cjs');

const LICENSES = repoPaths.abs('dictionary.package', 'catalog', 'common', 'dictionaries');
/** The notice of every language, then the one it says is reproduced beside it. */
const NOTICES = Object.freeze(['NOTICE.txt', 'en_agid_licence.txt']);
const DOWNLOADS = repoPaths.abs(
	'dictionary.package',
	'_generated',
	'common',
	'data',
	'word_downloads.json'
);

/** The name of a license in a release. */
const noticeName = (name) => `${products.name('app', 'asset_stem')}-words-${name}`;

/**
 * Every file to publish.
 * @param {{code: string, asset: string, bytes: number, sha256: string}[]} [languages] What the applications know.
 * @param {(code: string) => Buffer} [words] Makes the file of a language.
 * @returns {Map<string, Buffer>} Each file by its name in the release.
 */
function filesOf(
	{ languages } = JSON.parse(fs.readFileSync(DOWNLOADS, 'utf8')),
	words = packedWords
) {
	const files = new Map();
	for (const { code, asset, bytes, sha256 } of languages) {
		const file = words(code);
		if (file.length !== bytes || digestOf(file) !== sha256)
			throw new Error(
				`${asset}: ${file.length} bytes, SHA-256 ${digestOf(file)}, not what the applications expect: run npm run gen with the Node of .node-version`
			);
		files.set(asset, file);
	}
	for (const name of NOTICES)
		files.set(noticeName(name), fs.readFileSync(path.join(LICENSES, name)));
	return files;
}

module.exports = Object.freeze({ NOTICES, filesOf, noticeName });

if (require.main === module) {
	const [folder, ...rest] = process.argv.slice(2);
	if (!folder || rest.length > 0) throw new Error('usage: build-computer-words.cjs <folder>');
	const files = filesOf();
	fs.mkdirSync(folder, { recursive: true });
	for (const [name, bytes] of files) fs.writeFileSync(path.join(folder, name), bytes);
	console.log(`${files.size} files: ${[...files.keys()].join(', ')}`);
}
