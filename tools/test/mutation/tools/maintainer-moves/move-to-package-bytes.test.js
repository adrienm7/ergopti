// tools/test/mutation/tools/maintainer-moves/move-to-package-bytes.test.js

/**
 * ==============================================================================
 * MODULE: Package Move Bytes Mutation Suite
 * DESCRIPTION:
 * The bytes move-to-package.cjs leaves: a moved file that is no page keeps its
 * own, links included, a rewritten count file is left in the layout of the
 * repository's formatter, and a page in step is not written again. A page the
 * move cannot tie is named by its path.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import content from '../../../../lib/site/site-content.cjs';
import translation from '../../../../lib/modules/readme-translation.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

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

const OTHER = `${repoPaths.rel('packages')}/other`;
const README = '# other\n\nWhat.\n\n## Purpose\n\nWhy.\n';
const FRENCH =
	'# other\n\n<!-- translates: 0 -->\n\nQuoi.\n\n## Rôle\n\n<!-- translates: 0 -->\n\nPour.\n';

test('a page in step that the move does not change is not written again', (t) => {
	const tied = translation.stampReadme(
		content.readmeParts(README, 'README.md'),
		FRENCH,
		'README.fr.md'
	);
	const repo = world(t, {
		more: { [`${OTHER}/README.md`]: README, [`${OTHER}/README.fr.md`]: tied }
	});
	const page = path.join(repo.root, OTHER, 'README.fr.md');
	const before = new Date('2000-01-01T00:00:00Z');
	fs.utimesSync(page, before, before);
	const run = repo.run('move-to-package.cjs', [PREPARED, '--apply']);
	assert.equal(run.status, 0, run.stderr + run.stdout);
	assert.equal(fs.statSync(page).mtimeMs, before.getTime());
});

test('a package page short of a print is named by its path', (t) => {
	const french = FRENCH.replace('<!-- translates: 0 -->\n\n', '');
	const repo = world(t, {
		more: { [`${OTHER}/README.md`]: README, [`${OTHER}/README.fr.md`]: french }
	});
	const run = repo.run('move-to-package.cjs', [PREPARED, '--apply']);
	assert.equal(run.status, 1);
	assert.equal(
		run.stderr,
		`move-to-package: ${OTHER}/README.fr.md: 1 prints, where README.md has 2 parts\n`
	);
});
