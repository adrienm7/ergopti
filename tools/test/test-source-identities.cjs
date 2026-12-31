// tools/test/test-source-identities.cjs

/**
 * ==============================================================================
 * MODULE: Source Identities Test
 * DESCRIPTION:
 * The manifests beside the tracked Windows binaries name the sources of this
 * tree, and a move carries them along (source-identities.cjs).
 *
 * ROOT CAUSE:
 * The folder mover rewrote the sources of the navigation owner and of the proxy
 * relay and left their recorded identity as it was. Only the Windows job of the
 * rename drill looked, hours later, and its build refused the moved tree. The
 * drill now runs this check in the moved copy on Linux too.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { IDENTITIES, followIdentities, staleIdentities } = require('../lib/source-identities.cjs');

const files = gitPaths(REPO_ROOT, ['ls-files', '-z']);
const read = (file) => fs.readFileSync(path.join(REPO_ROOT, file), 'utf8');

// ----- The tree as it stands -----
assert.equal(IDENTITIES.length, 2);
assert.deepEqual(
	staleIdentities({ files, read }),
	[],
	'publish the binary again with its build script'
);

// ----- A planted move, which rewrites paths and texts -----
const [owner, relay] = IDENTITIES.map(({ holder }) => holder);
const command = path.posix.basename(relay, '.json');
const listed = JSON.parse(read(owner)).fingerprint_files;
const inputs = [
	owner,
	relay,
	...listed,
	...files.filter((file) => file.endsWith('.go') && !file.split('/').includes('tests')),
	...files.filter((file) => path.posix.basename(file) === 'go.mod')
];
const originals = new Map([...new Set(inputs)].map((file) => [file, read(file)]));
const root = path.posix.dirname(path.posix.dirname(owner));
// The folder of the sources, wherever the tree under test keeps it, and the driver's.
const sources = path.posix.dirname(listed.find((file) => file.endsWith('.def')));
const move = (text) => text.replaceAll(sources, 'zz_moved_sources').replaceAll(root, 'zz_moved');
/** The moved copy: what the mover wrote, by the new names. */
const movedTree = (texts) => {
	const moved = new Map(
		[...originals].map(([file, text]) => [move(file), texts.get(file) ?? text])
	);
	return {
		files: [...moved.keys()],
		// The two manifests are looked up where this checkout keeps them.
		read: (file) => moved.get([owner, relay].includes(file) ? move(file) : file)
	};
};
const rewritten = () => {
	const texts = new Map();
	for (const [file, text] of originals) {
		const next = file.endsWith('.go') ? `// moved\n${text}` : move(text);
		if (next !== text) texts.set(file, next);
	}
	return texts;
};

const left = rewritten();
assert.deepEqual(
	[...new Set(staleIdentities(movedTree(left)).map((line) => line.split(': ')[0]))],
	[owner, relay],
	'a move that does not follow them leaves both stale'
);

const followed = rewritten();
followIdentities(followed, originals, move);
assert.deepEqual(staleIdentities(movedTree(followed)), []);
const [before, after] = [originals.get(owner), followed.get(owner)].map((text) => JSON.parse(text));
assert.equal(after.dll_sha256, before.dll_sha256, 'the binary itself did not change');
assert.deepEqual(after.fingerprint_files, before.fingerprint_files.map(move).sort());
assert.ok(followed.get(owner).endsWith('}\n'), 'written as its builder writes it');

// ----- A source nobody listed, a changed one and a missing program are seen -----
const extra = path.posix.join(sources, 'zz.c');
const planted = (file, text) => {
	const tree = new Map([...originals, [file, text]]);
	return { files: [...tree.keys()], read: (name) => tree.get(name) };
};
assert.equal(staleIdentities(planted(extra, '')).length, 2, 'an unlisted source');
assert.equal(staleIdentities(planted(listed[0], 'changed')).length, 1, 'a changed source');
const goSource = files.find((file) => file.split('/').slice(-2).join() === `${command},main.go`);
assert.ok(goSource, 'the relay has a main.go');
assert.equal(staleIdentities(planted(goSource, 'changed')).length, 1, 'a changed relay source');
assert.throws(
	() => staleIdentities({ files: [...listed], read: (file) => originals.get(file) }),
	/no Go source under/
);

// ----- A record that was stale before is not made to look right -----
assert.throws(
	() =>
		followIdentities(new Map(), new Map([...originals, [listed[0], 'changed']]), (file) => file),
	/was stale before; publish the binary first/
);
// Nothing moved: nothing is written.
const untouched = new Map();
followIdentities(untouched, originals, (file) => file);
assert.equal(untouched.size, 0);

console.log(
	'[OK] the tracked Windows binaries name the sources of this tree, and a move carries them.'
);
