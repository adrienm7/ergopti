// tools/test/mutation/tools/maintainer-moves/move-to-package-bytes.test.js

/**
 * ==============================================================================
 * MODULE: Package Move Bytes Mutation Suite
 * DESCRIPTION:
 * The bytes move-to-package.cjs leaves: a moved file that is no page keeps its
 * own, links included, and a rewritten count file is left in the layout of the
 * repository's formatter.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { ENGINE, LINT, PKG, PREPARED, world } from './lib/package-world.js';

const MOVED = `${PKG}/src/windows/engine/x.ahk`;

test('a moved script keeps a link that only held at its old place', (t) => {
	const script = '; [o](../../../_shared/other.md)\n';
	const repo = world(t, { more: { [`${ENGINE}/x.ahk`]: script } });
	const run = repo.run('move-to-package.cjs', [PREPARED, '--apply']);
	assert.equal(run.status, 0, run.stderr + run.stdout);
	assert.equal(repo.read(MOVED), script);
});

test('a count file that is no ratchet baseline is rewritten as the formatter writes it', (t) => {
	const counts = `${LINT}/sizes.json`;
	const repo = world(t, { more: { [counts]: `{ "files": { "${ENGINE}/x.ahk": [1, 2] } }\n` } });
	const run = repo.run('move-to-package.cjs', [PREPARED, '--apply']);
	assert.equal(run.status, 0, run.stderr + run.stdout);
	assert.equal(repo.read(counts), `{\n\t"files": {\n\t\t"${MOVED}": [1, 2]\n\t}\n}\n`);
});
