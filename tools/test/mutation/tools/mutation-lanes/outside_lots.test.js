// tools/test/mutation/tools/mutation-lanes/outside_lots.test.js

/**
 * ==============================================================================
 * MODULE: The Lots Cut From The Files No Lot Held
 * DESCRIPTION:
 * The outside_lots_* configurations share one list between them. A file two of them
 * mutate is measured twice, hours for the pages people use, and each configuration
 * then keeps its own equivalents of it, which drift apart.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { gitPaths } from '../../../../lib/host/git-paths.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

const FOLDER = repoPaths.abs('tools', 'mutation', 'modules');
const LOT = /^outside_lots_\w+\.mutation\.json$/;

/** The patterns of one lot, in the order they are read; « ! » takes files out again. */
const patternsOf = (name) =>
	JSON.parse(fs.readFileSync(path.join(FOLDER, name), 'utf8')).targets.map(({ lane, mutate }) => ({
		lane,
		patterns: mutate.map((text) => {
			const out = text.startsWith('!');
			const glob = repoPaths.expand(out ? text.slice(1) : text);
			// Most files are told apart by the start of the pattern, far faster than by a glob.
			return { out, glob, start: glob.split(/[*?{[]/)[0] };
		})
	}));

/** The tracked files some patterns choose. */
const chosen = (patterns, files) =>
	files.filter((file) => {
		const last = patterns.findLast(
			({ glob, start }) => file.startsWith(start) && path.posix.matchesGlob(file, glob)
		);
		return last !== undefined && !last.out;
	});

test('no file is measured by two of the outside lots', () => {
	const lots = fs.readdirSync(FOLDER).filter((name) => LOT.test(name));
	assert.ok(lots.length > 1);
	const files = gitPaths(repoPaths.REPO_ROOT, ['ls-files', '-z']);
	const owners = new Map();
	for (const name of lots)
		for (const { lane, patterns } of patternsOf(name))
			for (const file of chosen(patterns, files)) {
				const key = `${lane} ${file}`;
				owners.set(key, [...(owners.get(key) ?? []), name]);
			}
	assert.ok(owners.size > 100);
	assert.deepEqual(
		[...owners].filter(([, names]) => new Set(names).size > 1),
		[]
	);
});
