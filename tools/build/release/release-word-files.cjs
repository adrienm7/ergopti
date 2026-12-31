// tools/build/release/release-word-files.cjs

/**
 * ==============================================================================
 * MODULE: The Word Files Of A Release
 * DESCRIPTION:
 * Makes sure a release holds the words its applications download. Every
 * computer asks the release it was installed from for the files that its
 * word_downloads.json names, and corrects nothing without them. The Android job
 * uploads those files beside its APK, but a release goes on without that job
 * when it fails, and the fast prerelease does not run it: the files that did not
 * come are written here from the same words. Then every one is read back, and a
 * size or a SHA-256 that is not the one the applications check stops the
 * release before anything is published.
 *
 * USAGE:  node release-word-files.cjs <folder of the assets>
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const repoPaths = require('../../lib/repo-paths.cjs');
const { digestOf, packedWords } = require('../../lib/published-words.cjs');

/** What the applications of the computers ship: the name, size and SHA-256 of each file. */
const LISTED = repoPaths.abs('ergoptia.shared', 'dictionary', 'data', 'word_downloads.json');

/**
 * Writes the word files a folder lacks, then checks every one.
 * @param {string} folder The assets of the release.
 * @param {{code: string, asset: string, bytes: number, sha256: string}[]} languages What the applications ask for.
 * @returns {string[]} The files written here.
 */
function complete(folder, languages) {
	if (languages.length === 0) throw new Error('the applications name no word file');
	const written = [];
	for (const { code, asset } of languages) {
		const target = path.join(folder, asset);
		if (fs.existsSync(target)) continue;
		fs.writeFileSync(target, packedWords(code));
		written.push(asset);
	}
	const wrong = languages.filter(({ asset, bytes, sha256 }) => {
		const held = fs.readFileSync(path.join(folder, asset));
		return held.length !== bytes || digestOf(held) !== sha256;
	});
	if (wrong.length > 0)
		throw new Error(
			`${wrong.map(({ asset }) => asset).join(', ')}: not the bytes the applications check; every computer would refuse these words`
		);
	return written;
}

/** Completes the folder named on the command line. */
function main() {
	const folder = process.argv[2];
	if (!folder) throw new Error('usage: release-word-files.cjs <folder of the assets>');
	const { languages } = JSON.parse(fs.readFileSync(LISTED, 'utf8'));
	const written = complete(folder, languages);
	console.log(
		`release word files: ${languages.length} checked, ${written.length === 0 ? 'none' : written.join(', ')} written here`
	);
}

if (require.main === module) main();

module.exports = { LISTED, complete };
