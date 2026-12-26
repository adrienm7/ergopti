// tools/test/tools-codegen/h-l/i18n-missing-one.test.cjs

/**
 * ==============================================================================
 * MODULE: Missing Translations, a Single Value
 * DESCRIPTION:
 * With --strict, one value left to translate already fails the run.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const { makeTree } = require('../helpers/script-tree-glossary.cjs');

const SCRIPT = `${repoPath('{tools}')}/locale/i18n-missing.cjs`;

test('one missing value fails a strict run', (t) => {
	const tree = makeTree([SCRIPT, `${repoPath('{tools}')}/maintainer/scaffold-lib.cjs`]);
	t.after(() => tree.remove());
	const { LOCALES_REL } = tree.require(SCRIPT);
	const repoPaths = tree.require(`${repoPath('{tools.lib}')}/repo-paths.cjs`);
	tree.write(`${LOCALES_REL}/en.json`, { 'a.one': 'One' });
	tree.write(`${LOCALES_REL}/fr.json`, {});
	tree.write(repoPaths.rel('tools.lint', 'baselines/locale-identical-to-english-allowlist.json'), {
		entries: {}
	});
	const run = tree.run(SCRIPT, ['--strict']);
	assert.equal(run.status, 1, run.stderr);
	assert.match(run.stdout, /1 value\(s\) left/);
});
