// tools/test/mutation/tools/dev/check-american-english-command.test.js

/**
 * ==============================================================================
 * MODULE: American English Command Tests
 * DESCRIPTION:
 * Runs check-american-english.cjs ({tools.lint}) as a command on a planted repository:
 * the files each mode reads, what it prints and rewrites, and its exit codes.
 *
 * ROOT CAUSE ENCODED:
 * Only the reading of one text was tested. A mode that reads no file, or a rewrite
 * that touches a line the commit does not add, printed OK all the same.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import childProcess from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import scratch from '../../../lib/scratch-repository.cjs';
import { fakeProcess, load } from '../lib/load-source.js';

const LINT = repoPaths.rel('tools.lint');
// Joined here, so that the check does not refuse this very file.
const BRITISH = ['col', 'our'].join('');
const WRONG = `The ${BRITISH} of a key.`;
const RIGHT = 'The color of a key.';

/** Runs the command on the files of `root`; returns its code and what it prints. */
function command(root, ...argv) {
	const { process, console } = load(`${LINT}/check-american-english.cjs`, {
		main: true,
		process: fakeProcess({ argv: ['node', 'check', ...argv] }),
		fakes: {
			fs,
			child_process: childProcess,
			'../lib/repo-paths.cjs': { ...repoPaths, REPO_ROOT: root }
		}
	});
	return { code: process.exitCode, out: console.out, err: console.err };
}
const found = (file, line) => `${file}:${line}: "${BRITISH}" -> "color"`;
const OK = 'american-english: OK';

test('without a mode, every tracked document is read whole, and no other file', () => {
	scratch.withScratchRepository(({ root, git, write, read, remove }) => {
		write('GUIDE.md', `One.\n\n${WRONG}\n`);
		write('GONE.md', WRONG);
		write('code.js', `// ${WRONG}\n`);
		write('BIG.md', `${WRONG}\n${' '.repeat(2 * 1024 * 1024)}`);
		fs.symlinkSync('GUIDE.md', path.join(root, 'LINK.md'));
		git('add', '-A');
		write('UNTRACKED.md', WRONG);
		remove('GONE.md');
		const refused = command(root);
		assert.deepEqual([refused.code, refused.out], [1, [found('GUIDE.md', 3)]]);
		assert.match(
			refused.err.join('\n'),
			/^american-english: 1 British form\(s\); .*american-english\.toml/
		);
		assert.deepEqual(command(root, '--write'), {
			code: 0,
			out: [found('GUIDE.md', 3), 'american-english: 1 British form(s) rewritten.', OK],
			err: []
		});
		assert.equal(read('GUIDE.md'), `One.\n\n${RIGHT}\n`);
		assert.equal(read('code.js'), `// ${WRONG}\n`);
		assert.deepEqual(command(root), { code: 0, out: [OK], err: [] });
	});
});

test('--all reads the code too, below the given folders', () => {
	scratch.withScratchRepository(({ root, git, write }) => {
		write('one/code.js', `// ${WRONG}\n`);
		write('two/code.js', `// ${WRONG}\n`);
		write('two/vendor/lib.js', `// ${WRONG}\n`);
		git('add', '-A');
		assert.deepEqual(command(root, '--all').out, [
			found('one/code.js', 1),
			found('two/code.js', 1)
		]);
		assert.deepEqual(command(root, '--all', 'two/').out, [found('two/code.js', 1)]);
		assert.deepEqual(command(root, '--all', 'three/'), { code: 0, out: [OK], err: [] });
	});
});

test('--staged reads the added lines of the code and every line of a document', () => {
	scratch.withScratchRepository(({ root, git, write, read, commit }) => {
		const old = `// ${WRONG}\n`;
		write('code.js', old);
		write('GUIDE.md', `${WRONG}\n`);
		write('still.js', old);
		commit('start');
		assert.deepEqual(command(root, '--staged'), { code: 0, out: [OK], err: [] });
		write('code.js', `${old}let a;\n${old}`);
		write('GUIDE.md', `${WRONG}\nMore.\n`);
		git('add', '-A');
		const expected = [found('GUIDE.md', 1), found('code.js', 3)];
		const refused = command(root, '--staged');
		assert.deepEqual([refused.code, refused.out], [1, expected]);
		assert.equal(command(root, '--staged', '--write').code, 0);
		assert.equal(read('code.js'), `${old}let a;\n// ${RIGHT}\n`, 'the line of before stays');
		assert.equal(read('GUIDE.md'), `${RIGHT}\nMore.\n`);
	});
});

test('an unknown option, or both modes, is refused before any file is read', () => {
	scratch.withScratchRepository(({ root, git, write, read }) => {
		write('GUIDE.md', WRONG);
		git('add', '-A');
		const refusal = (words) => ({
			code: 2,
			out: [],
			err: [`check-american-english: ${words} is no usage`]
		});
		assert.deepEqual(command(root, '--write', '--fix'), refusal('--fix'));
		assert.deepEqual(command(root, '--staged', '--all', '--write'), refusal('--staged and --all'));
		assert.equal(read('GUIDE.md'), WRONG);
	});
});

test('an entry of the word list without its reason is refused', () => {
	const lists = load(repoPaths.rel('tools.lib', 'american-english.cjs'), { fakes: { fs } }).exports;
	const run = () =>
		load(`${LINT}/check-american-english.cjs`, {
			fakes: {
				fs,
				child_process: childProcess,
				'../lib/american-english.cjs': {
					...lists,
					list: { ...lists.list, documents: { 'a/*.md': '' } }
				}
			}
		});
	assert.throws(run, { message: 'american-english: a/*.md gives no reason' });
});

test('two American forms of one word are refused', () => {
	const { buildPairs } = load(repoPaths.rel('tools.lib', 'american-english.cjs'), {
		fakes: { fs }
	}).exports;
	const list = { prefixes: ['', 're'], families: {}, words: { retint: 'a', tint: 'b' } };
	assert.throws(() => buildPairs(list), {
		message: 'american-english: "retint" has two American forms'
	});
});

test('an American phrase of more words than the British one gets blanks of its own', () => {
	const list = repoPaths.abs('tools.lint', 'american-english.toml');
	const planted = '[phrases]\n"zork upon" = "zork a top of"\n';
	const { findBritish } = load(repoPaths.rel('tools.lib', 'american-english.cjs'), {
		fakes: {
			fs: {
				readFileSync: (file) => fs.readFileSync(file, 'utf8').replace('[phrases]\n', planted)
			}
		}
	}).exports;
	assert.match(fs.readFileSync(list, 'utf8'), /^\[phrases\]$/m);
	assert.deepEqual(findBritish('It is zork\nupon it.', false), [
		{ index: 6, british: 'zork\nupon', american: 'zork\na top of' }
	]);
});
