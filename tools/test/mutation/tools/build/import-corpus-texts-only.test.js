// tools/test/mutation/tools/build/import-corpus-texts-only.test.js

/**
 * ==============================================================================
 * MODULE: Corpus Text Import Selection Tests
 * DESCRIPTION:
 * --only names one listed text. A name that lists nothing, such as a typo, is
 * refused: the command used to succeed while writing nothing.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { load, memoryFs } from './lib/load-module.js';

/**
 * Runs the command with --only over one listed ebook and one listed work.
 * @param {string} only The output asked for.
 * @returns {object} The loaded command and its file system.
 */
function run(only) {
	const fs = memoryFs({
		[repoPaths.abs('corpus.common', 'text_sources.json')]: JSON.stringify({
			schema_version: 1,
			texts: [{ output: 'g/book.txt', gutenberg_id: 1 }],
			wikisource_texts: [{ output: 'w/work.txt', work: 'W' }]
		}),
		[repoPaths.abs('corpus.common', 'register.json')]: JSON.stringify({ files: {} })
	});
	const tool = load('imports/import-corpus-texts.cjs', {
		main: true,
		argv: ['node', 'tool', '--only', only],
		modules: { 'node:fs': fs }
	});
	return { ...tool, fs };
}

test('an output text_sources.json does not list is refused', () => {
	const tool = run('g/boook.txt');
	assert.equal(tool.exit, 1);
	assert.deepEqual(tool.err, [
		'import-corpus-texts: --only g/boook.txt: text_sources.json lists no such output'
	]);
	assert.deepEqual(tool.fs.calls.writes, []);
});

test('a listed ebook or work passes the selection and meets the register', () => {
	for (const only of ['g/book.txt', 'w/work.txt']) {
		const tool = run(only);
		assert.equal(tool.err.length, 1);
		assert.match(
			tool.err[0],
			new RegExp(`^import-corpus-texts: ${only}: .* must list it with url`)
		);
	}
});
