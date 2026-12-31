// tools/test/test-american-english-command.cjs

/**
 * ==============================================================================
 * MODULE: American English Command Tests
 * DESCRIPTION:
 * Runs the check on a planted repository: the files each mode reads, those it
 * leaves out, what it prints, what --write rewrites and the usages it refuses.
 *
 * ROOT CAUSE ENCODED:
 * The reading of a text had cases, the command around it none: a mode that read
 * no file would have found the whole repository American.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { rel } = require('../lib/repo-paths.cjs');
const { preloadPatch } = require('./lib/preload-patch.cjs');
const { withScratchRepository } = require('./lib/scratch-repository.cjs');
const { assertSilentImport } = require('./lib/silent-import.cjs');

const SCRIPT = require.resolve('../lint/check-american-english.cjs');
const LIST = require.resolve('../lib/american-english.cjs');
const LIMIT = 2 * 1024 * 1024;
// In two parts, or the check would refuse this file.
const WORD = ['col', 'our'].join('');
const BRITISH = `// The ${WORD} of a key.\n`;
const AMERICAN = '// The color of a key.\n';
const DOCUMENT = rel('docs', 'development.md');

const MOUNTS = "{ mountList: () => [{ to: 'mounted/copy' }, { to: 'single.js' }] }";
const OUTPUTS = "{ allOutputs: () => ['made.js', 'CONTRIBUTING.md'] }";
/** Answers for a module without loading it: the real ones read the whole repository. */
const inPlaceOf = (file, given) =>
	`require.cache[${JSON.stringify(file)}] = { id: '', loaded: true, exports: ${given} };\n`;

/** The preload that points the check at a planted repository, its own list of words kept. */
const preloadOf = (root, list = '{}') =>
	inPlaceOf(require.resolve('../build/mounts/build-module-mounts.cjs'), MOUNTS) +
	inPlaceOf(require.resolve('../build/generators/generators.cjs'), OUTPUTS) +
	preloadPatch([
		[require.resolve('../lib/english-prose.cjs'), '{}'],
		[LIST, `{ list: { ...require(${JSON.stringify(LIST)}).list, ...${list} } }`],
		[require.resolve('../lib/repo-paths.cjs'), `{ REPO_ROOT: ${JSON.stringify(root)} }`]
	]);

/** Runs the command on a planted repository. */
function commandOn(root, { list, search } = {}) {
	const preload = path.join(root, '.git', 'preload.cjs');
	return (...args) => {
		fs.writeFileSync(preload, preloadOf(root, list));
		const done = spawnSync(process.execPath, ['--require', preload, SCRIPT, ...args], {
			encoding: 'utf8',
			env: { ...process.env, ...(search ? { PATH: search } : {}) }
		});
		return { ...done, lines: done.stdout.split('\n').slice(0, -1) };
	};
}

const refusal = (count) =>
	`american-english: ${count} British form(s); the repository writes American English ` +
	`(${rel('tools.lint')}/american-english.toml): npm run fix:american-english rewrites those of the ` +
	'texts for users, with -- --staged those of the next commit.\n';
const found = (file, line = 1) => `${file}:${line}: "${WORD}" -> "color"`;

function finds(done, files) {
	assert.equal(done.status, 1, done.stderr);
	assert.deepEqual(done.lines, files);
	assert.equal(done.stderr, refusal(files.length));
}

function passes(done, lines = ['american-english: OK']) {
	assert.deepEqual([done.status, done.stderr, done.lines], [0, '', lines]);
}

/** Every kind of file: read by users, a document, other code, and what is left out. */
function plant({ root, write, git }) {
	for (const file of [
		'CONTRIBUTING.md',
		'README.md',
		DOCUMENT,
		'code/a.js',
		'code/deep/b.js',
		'made.js',
		'mounted/copy/c.js',
		'mounted/copying.js',
		'single.js',
		'vendor/d.js'
	])
		write(file, BRITISH);
	write('big.js', BRITISH + ' '.repeat(LIMIT - BRITISH.length));
	write('bigger.js', BRITISH + ' '.repeat(LIMIT + 1 - BRITISH.length));
	write('gone.js', BRITISH);
	git('add', '-A');
	fs.rmSync(path.join(root, 'gone.js'));
	if (process.platform === 'win32') return;
	fs.symlinkSync('README.md', path.join(root, 'link.md'));
	git('add', 'link.md');
}

/** Commits what is planted as it is staged, so that nothing is left for the next commit. */
const commitStaged = ({ git }) => git('commit', '-q', '-m', 'planted');

function eachModeReadsItsFiles(repository) {
	plant(repository);
	commitStaged(repository);
	const run = commandOn(repository.root);
	// A generated text that a user reads is checked all the same.
	const whole = ['CONTRIBUTING.md', 'README.md', DOCUMENT];
	finds(
		run(),
		whole.map((file) => found(file))
	);
	const others = ['big.js', 'code/a.js', 'code/deep/b.js', 'mounted/copying.js'];
	const every = [...whole, ...others].sort();
	finds(
		run('--all'),
		every.map((file) => found(file))
	);
	finds(
		run('--all', 'code/', 'READ'),
		['README.md', 'code/a.js', 'code/deep/b.js'].map((file) => found(file))
	);
	passes(run('code/'));
	passes(run('--all', 'nowhere/'));
}

function theNextCommitIsReadByItsLines({ root, write, read, git, commit }) {
	write('code.js', `${AMERICAN}${BRITISH}`);
	write('removed.js', BRITISH);
	write('README.md', BRITISH);
	write('still.js', BRITISH);
	commit('start');
	const run = commandOn(root);
	passes(run('--staged'));
	write('code.js', `${AMERICAN}${BRITISH}\n${BRITISH}`);
	write('README.md', `${BRITISH}\nAnother line.\n`);
	git('rm', '-q', 'removed.js');
	git('add', '-A');
	// A text for users is read whole; elsewhere the older line is left alone.
	finds(run('--staged'), [found('README.md'), found('code.js', 4)]);
	passes(run('--staged', '--write'), [
		found('README.md'),
		found('code.js', 4),
		'american-english: 2 British form(s) rewritten.',
		'american-english: OK'
	]);
	assert.equal(read('code.js'), `${AMERICAN}${BRITISH}\n${AMERICAN}`);
	assert.equal(read('README.md'), `${AMERICAN}\nAnother line.\n`);
	assert.equal(read('still.js'), BRITISH);
	const long = new Date('2026-01-01T00:00:00Z');
	const readme = path.join(root, 'README.md');
	fs.utimesSync(readme, long, long);
	passes(run('--write'), [
		'american-english: 0 British form(s) rewritten.',
		'american-english: OK'
	]);
	assert.equal(+fs.statSync(readme).mtime, +long, 'a file already American is not touched');
}

function wrongUsesAreRefused({ root }) {
	const run = commandOn(root);
	for (const [args, said] of [
		[['--nothing'], '--nothing'],
		[['--all', '--staged'], '--all and --staged']
	]) {
		const refused = run(...args);
		assert.equal(refused.status, 2);
		assert.equal(refused.stderr, `check-american-english: ${said} is no usage\n`);
		assert.equal(refused.stdout, '');
	}
	const silent = commandOn(root, { list: "{ documents: { '*.md': '' } }" })();
	assert.equal(silent.status, 1);
	assert.match(silent.stderr, /Error: american-english: \*\.md gives no reason/);
}

/** A listing over 64 MiB is refused, never cut. */
function aListingHasItsBudget({ root }) {
	if (process.platform === 'win32') return;
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'american-git-'));
	try {
		const program = `#!${process.execPath}\nprocess.stdout.write('x'.repeat(${64 * 1024 * 1024 + 1}));\n`;
		fs.writeFileSync(path.join(folder, 'git'), program, { mode: 0o755 });
		const refused = commandOn(root, { search: folder })('--all');
		assert.equal(refused.status, 1);
		assert.match(refused.stderr, /ENOBUFS/);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

for (const scenario of [
	eachModeReadsItsFiles,
	theNextCommitIsReadByItsLines,
	wrongUsesAreRefused,
	aListingHasItsBudget
])
	withScratchRepository(scenario);
assertSilentImport(SCRIPT);
console.log('PASS American English command: what each mode reads, prints, rewrites and refuses');
