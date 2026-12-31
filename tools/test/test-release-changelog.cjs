// tools/test/test-release-changelog.cjs

/**
 * ==============================================================================
 * MODULE: Release Changelog Test
 * DESCRIPTION:
 * Runs the tests of the changelog builder, which also read the hand-written
 * release highlights.
 *
 * ROOT CAUSE ENCODED:
 * Only the publication ran them: a note in French, or one the builder cannot
 * read, was found once the release existed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');

const PYTHON = process.env.PYTHON || (process.platform === 'win32' ? 'python' : 'python3');

const run = spawnSync(PYTHON, ['-m', 'unittest', '--verbose', 'build_changelog_test'], {
	cwd: repoPaths.abs('tools.build', 'release'),
	env: { ...process.env, PYTHONDONTWRITEBYTECODE: '1' },
	encoding: 'utf8'
});
if (run.error) throw run.error;
assert.equal(run.status, 0, run.stdout + run.stderr);
assert.match(
	run.stderr,
	/test_the_tracked_notes_are_english_lines .*ok/,
	'the tracked notes are read'
);
console.log('[OK] the changelog opens with the notes a release has not shown yet.');
