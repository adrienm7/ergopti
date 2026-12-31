// tools/test/test-release-word-files.cjs

/**
 * ==============================================================================
 * MODULE: Release Word Files Test
 * DESCRIPTION:
 * A release holds every word file its applications ask for, whether or not the
 * Android job built them, with the very bytes the applications check; and the
 * publication runs that step before its first side effect.
 *
 * USAGE:  npm run test:release-word-files
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const { LISTED, complete } = require('../build/release/release-word-files.cjs');
const { packedWords } = require('../lib/published-words.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { readSpelled } = require('./lib/spelled-paths.cjs');

const { languages } = JSON.parse(fs.readFileSync(LISTED, 'utf8'));
const names = languages.map(({ asset }) => asset);

/** Runs `body` over an empty folder of assets. */
function withFolder(body) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-release-words-'));
	try {
		body(folder);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

// Without the Android job, every file is written here, as the applications ask for it.
withFolder((folder) => {
	assert.deepEqual(complete(folder, languages), names);
	assert.deepEqual(fs.readdirSync(folder).sort(), [...names].sort());
	assert.deepEqual(complete(folder, languages), [], 'files already there are kept');
});

const [first, second] = languages;
const pair = [first, second];

// A file the Android job uploaded stays, and only what lacks is written.
withFolder((folder) => {
	fs.writeFileSync(path.join(folder, first.asset), packedWords(first.code));
	assert.deepEqual(complete(folder, pair), [second.asset]);
});

// Words that are not those the applications check stop the release, whatever their size.
withFolder((folder) => {
	const bytes = packedWords(first.code);
	bytes[bytes.length - 1] ^= 1;
	fs.writeFileSync(path.join(folder, first.asset), bytes);
	assert.throws(() => complete(folder, pair), new RegExp(`${first.asset}: not the bytes`));
	fs.writeFileSync(path.join(folder, first.asset), '');
	assert.throws(() => complete(folder, pair), new RegExp(`${first.asset}: not the bytes`));
});
assert.throws(() => complete('unused', []), /name no word file/);

const action = readSpelled(repoPaths.abs('github', 'actions', 'publish-release', 'action.yml'));
const order = [
	'- name: Bring every downloaded asset to the top of release-assets',
	`run: node ${repoPaths.rel('tools.build', 'release/release-word-files.cjs')} release-assets`,
	'- name: Create git tag'
].map((text) => action.indexOf(text));
assert.ok(
	order.every((at, index) => at >= 0 && (index === 0 || at > order[index - 1])),
	'the publication completes and checks the word files after it gathers its assets and before it tags'
);

console.log(
	`release word files: ${languages.length} languages, written, kept and refused as they must.`
);
