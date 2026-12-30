// tools/test/test-format-entry.cjs

/**
 * ==============================================================================
 * MODULE: Formatter Entry Point
 * DESCRIPTION:
 * What each command of the formatter (format.cjs) reads, writes, refuses and prints,
 * on planted checkouts with a stand-in for Ruff, and how the whole-tree check
 * splits its work.
 *
 * ROOT CAUSE ENCODED:
 * The formatter only ran on the repository itself, so its refusals (another
 * Ruff, a partly staged file, an empty walk) were never exercised.
 * ==============================================================================
 */

'use strict';

// A hook's GIT_DIR / GIT_INDEX_FILE must not reach a fixture repository's git calls.
require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { rel } = require('../lib/repo-paths.cjs');
const { withScratchRepository } = require('./lib/scratch-repository.cjs');
const format = require('../lint/format.cjs');

const tools = fs.mkdtempSync(path.join(os.tmpdir(), 'format-ruff-'));
const calls = path.join(tools, 'calls');
/** A stand-in for Ruff: it records its command and fails when the tree says so. */
function standIn(version) {
	const file = path.join(tools, `ruff-${version}.js`);
	fs.writeFileSync(
		file,
		`const fs = require('node:fs');
const args = process.argv.slice(2);
if (args[0] === '--version') console.log('ruff ${version}');
else {
	fs.appendFileSync(${JSON.stringify(calls)}, args.join(' ') + '\\n');
	if (fs.existsSync('ruff-fails')) {
		console.error('error: Failed to parse bad.py:1:7');
		process.exit(1);
	}
	console.log('1 file reformatted');
}
`
	);
	return [process.execPath, file];
}
const ruff = standIn(format.RUFF_VERSION);
/** The Ruff commands run since the last call. */
const ran = () => {
	const lines = fs.existsSync(calls) ? fs.readFileSync(calls, 'utf8').split('\n') : [''];
	fs.rmSync(calls, { force: true });
	return lines.slice(0, -1);
};

/** Runs a command and keeps what it prints. */
async function said(args, input) {
	const lines = [];
	const saved = { log: console.log, error: console.error, write: process.stdout.write };
	console.log = console.error = (line) => lines.push(line);
	process.stdout.write = (text) => lines.push(text);
	try {
		return { status: await format.main(args, input), lines };
	} finally {
		Object.assign(console, { log: saved.log, error: saved.error });
		process.stdout.write = saved.write;
	}
}

const CLEAN = 'const x = { a: 1 };\n';
const MESSY = 'const  x = {a:1}\n';
const USAGE =
	`usage: node ${rel('tools.lint', 'format.cjs')} --check | --check-changed | --write | ` +
	'--staged | --ruff-version';

/** Runs a body on a fresh checkout with the repository's Prettier settings. */
function onCheckout(body) {
	return withScratchRepository((repo) => {
		repo.write('.prettierrc', '{ "singleQuote": true, "trailingComma": "none" }\n');
		return body(repo);
	});
}

/** The commands that need no checkout. */
async function commandLine() {
	assert.deepEqual(await said(['--ruff-version']), {
		status: 0,
		lines: [`${format.RUFF_VERSION}\n`]
	});
	for (const args of [[], ['--bogus'], ['--check', '--write'], ['--che', 'ck']])
		assert.deepEqual(await said(args), { status: 1, lines: [USAGE] }, args.join(' '));
	assert.throws(() => format.main(['--check-changed'], { env: {} }), {
		message: '--check-changed requires VERIFY_CHANGE_SCOPE, set by verify-change'
	});
	const cli = (...args) =>
		spawnSync(process.execPath, [require.resolve('../lint/format.cjs'), ...args], {
			encoding: 'utf8',
			env: { ...process.env, VERIFY_CHANGE_SCOPE: '' }
		});
	const version = cli('--ruff-version');
	assert.deepEqual([version.status, version.stdout], [0, `${format.RUFF_VERSION}\n`]);
	const usage = cli();
	assert.deepEqual([usage.status, usage.stderr], [1, `${USAGE}\n`]);
	const refused = cli('--check-changed');
	assert.deepEqual(
		[refused.status, refused.stderr],
		[1, '[format] --check-changed requires VERIFY_CHANGE_SCOPE, set by verify-change\n']
	);
}

/** --check-changed reads the files a verification names, and only them. */
async function changedFiles({ root, write }) {
	const scope = path.join(tools, 'scope');
	const check = (files) => {
		fs.writeFileSync(scope, files.map((file) => `${file}\0`).join(''));
		return said(['--check-changed'], { root, ruff, env: { VERIFY_CHANGE_SCOPE: scope } });
	};
	const counted = (pretty, python) =>
		`[format] checked ${pretty} Prettier and ${python} Ruff file(s) of this change.`;
	write('a.js', CLEAN);
	write('b.py', '');
	write('notes.txt', MESSY);
	write('-dash.js', CLEAN);
	write('.prettierignore', 'skipped.js\n');
	write('skipped.js', MESSY);
	assert.deepEqual(await check([]), { status: 0, lines: [counted(0, 0)] });
	assert.deepEqual(await check(['a.js', 'b.py', 'notes.txt', 'gone.js']), {
		status: 0,
		lines: [counted(1, 1)]
	});
	assert.deepEqual(ran(), ['format --check --force-exclude -- b.py']);
	assert.deepEqual(await check(['-dash.js', 'skipped.js']), {
		status: 0,
		lines: [counted(2, 0)]
	});
	const differs = 'Formatting differs: run npm run format.';
	write('ruff-fails', '');
	assert.deepEqual(await check(['b.py']), { status: 1, lines: [counted(0, 1), differs] });
	write('messy.js', MESSY);
	assert.deepEqual(await check(['messy.js']), { status: 1, lines: [counted(1, 0), differs] });
	assert.deepEqual(ran(), ['format --check --force-exclude -- b.py']);
	// Without a Ruff command of its own a run uses the one on PATH, and
	// Prettier's report reaches the terminal.
	const found = process.env.PATH;
	process.env.PATH = '';
	fs.writeFileSync(scope, 'b.py\0');
	try {
		assert.throws(
			() => format.main(['--check-changed'], { root, env: { VERIFY_CHANGE_SCOPE: scope } }),
			/^Error: Ruff is not installed/
		);
	} finally {
		process.env.PATH = found;
	}
	fs.writeFileSync(scope, 'messy.js\0');
	const printed = spawnSync(
		process.execPath,
		[
			'-e',
			`require(${JSON.stringify(require.resolve('../lint/format.cjs'))})` +
				`.main(['--check-changed'], { root: process.cwd() })`
		],
		{ cwd: root, encoding: 'utf8', env: { ...process.env, VERIFY_CHANGE_SCOPE: scope } }
	);
	assert.match(printed.stderr, /messy\.js/);
}

/** --staged formats what is staged, stages it again and refuses a partial file. */
async function stagedFiles({ root, write, read, git }) {
	const staged = () => said(['--staged'], { root, ruff });
	const index = (file) => git('show', `:${file}`);
	write('notes.txt', MESSY);
	git('add', '-A');
	git('commit', '-q', '-m', 'base');
	assert.deepEqual(await staged(), { status: 0, lines: [] });
	// One kind of file at a time starts only its own formatter.
	write('-v.js', MESSY);
	write('unstaged.js', MESSY);
	git('add', '--', '-v.js');
	assert.deepEqual(await staged(), { status: 0, lines: [] });
	assert.equal(read('-v.js'), CLEAN);
	assert.equal(read('unstaged.js'), MESSY, 'only the staged files are written');
	assert.deepEqual(ran(), []);
	write('only.py', '');
	git('add', 'only.py');
	assert.deepEqual(await staged(), { status: 0, lines: [] });
	assert.deepEqual(ran(), ['format --force-exclude -- only.py']);
	git('commit', '-q', '-m', 'one kind each');
	write('a.js', MESSY);
	write('b.py', 'x=1\n');
	git('add', 'a.js', 'b.py');
	assert.deepEqual(await staged(), { status: 0, lines: [] });
	assert.equal(index('a.js'), CLEAN.trim());
	assert.equal(read('a.js'), CLEAN);
	assert.deepEqual(ran(), ['format --force-exclude -- b.py']);

	write('a.js', MESSY);
	write('b.py', 'x=2\n');
	assert.deepEqual(await staged(), {
		status: 1,
		lines: [
			'[format] These staged files also have unstaged changes; formatting them would stage those too:',
			'  a.js',
			'  b.py',
			'[format] Stage or discard the rest of each file, then commit again.'
		]
	});
	git('reset', '-q', '--hard');

	write('broken.js', 'const = ;\n');
	git('add', 'broken.js');
	assert.equal((await staged()).status, 1, 'a file Prettier cannot read is refused');
	git('rm', '-q', '--cached', 'broken.js');

	write('c.py', 'x = 1\n');
	git('add', 'c.py');
	write('ruff-fails', '');
	// A commit is refused with the reason: « --quiet » hid it with the rest.
	assert.deepEqual(await staged(), {
		status: 1,
		lines: ['error: Failed to parse bad.py:1:7']
	});
	assert.deepEqual(ran(), ['format --force-exclude -- c.py']);
}

/** --check and --write cover the whole tree with both formatters. */
async function wholeTree({ root, write, read, remove, git }) {
	const run = (mode, command = ruff) => said([mode], { root, ruff: command });
	// An unknown file, an empty folder and a name that looks like an option.
	write('notes.txt', MESSY);
	write('-dash.js', CLEAN);
	fs.mkdirSync(path.join(root, 'bare'));
	write('tree/a.js', CLEAN);
	git('add', '-A');
	assert.deepEqual(await run('--check'), { status: 0, lines: [] });
	assert.deepEqual(ran(), ['format --check .']);
	write('tree/b.js', MESSY);
	// Each differing file is named once: every process reads its own share only.
	const reported = [];
	const { write: stderr } = process.stderr;
	process.stderr.write = (chunk) => reported.push(String(chunk));
	try {
		assert.deepEqual(await run('--check'), {
			status: 1,
			lines: ['Formatting differs: run npm run format.']
		});
	} finally {
		process.stderr.write = stderr;
	}
	assert.equal(reported.join('').split('tree/b.js').length - 1, 1, reported.join(''));
	assert.deepEqual(await run('--write'), { status: 0, lines: [] });
	assert.equal(read('tree/b.js'), CLEAN);
	assert.deepEqual(ran(), ['format --check .', 'format .']);
	write('ruff-fails', '');
	assert.deepEqual(await run('--write'), {
		status: 1,
		lines: ['Formatting failed (see above).']
	});
	assert.equal((await run('--check')).status, 1);
	remove('ruff-fails');
	ran();

	await assert.rejects(run('--check', ['zz-no-such-ruff']), {
		message:
			`Ruff is not installed. Install the pinned release: pip install ruff==${format.RUFF_VERSION}` +
			` (or uv tool install ruff@${format.RUFF_VERSION}).`
	});
	await assert.rejects(run('--check', standIn('0.0.1')), {
		message:
			`Ruff 0.0.1 is installed, the repository is formatted with Ruff ${format.RUFF_VERSION}: ` +
			`pip install ruff==${format.RUFF_VERSION}.`
	});
	assert.deepEqual(ran(), [], 'another Ruff formats nothing');
	// The one-file writer other tools use.
	write('tree/c.js', MESSY);
	write('-v.js', MESSY);
	write('tree/unnamed.js', MESSY);
	format.prettierWrite(['tree/c.js', '-v.js'], root);
	assert.equal(read('tree/unnamed.js'), MESSY, 'only the named files are written');
	assert.equal(read('tree/c.js'), CLEAN);
	assert.equal(read('-v.js'), CLEAN);
	assert.throws(
		() => format.prettierWrite(['x.js'], path.join(root, 'zz-absent')),
		/ could not run: spawnSync .*ENOENT$/
	);
	assert.throws(
		() => format.main(['--staged'], { root: tools }),
		/^Error: git diff --cached .* failed: \S/
	);
	write('tree/d.js', 'const = ;\n');
	assert.throws(() => format.prettierWrite(['tree/d.js'], root), {
		message: 'prettier --write failed (status 2) on tree/d.js'
	});
}

/** Java has its own formatter, for the folders that opted in and no other file of them. */
async function javaTree({ root, write, read, git }) {
	const run = (mode) => said([mode], { root, ruff });
	write('app/.java-format.json', '{ "useTabs": true }\n');
	write('app/A.java', 'class A {\n    int  x = 1;\n}\n');
	write('app/notes.txt', MESSY);
	git('add', '-A');
	assert.equal((await run('--check')).status, 1, 'a messy Java file differs');
	assert.equal((await run('--write')).status, 0);
	assert.equal(read('app/A.java'), 'class A {\n\n\tint x = 1;\n}\n');
	assert.equal(read('app/notes.txt'), MESSY);
	assert.deepEqual(await run('--check'), { status: 0, lines: [] });
	write('app/A.java', 'class {\n');
	git('add', '-A');
	assert.equal((await run('--staged')).status, 1, 'unreadable Java is refused');
	ran();
}

/** A walk that finds nothing, and a Prettier that is stopped, are failures. */
async function brokenRuns({ root, write }) {
	await withScratchRepository((empty) =>
		assert.rejects(format.prettierTree('--check', { root: empty.root }), {
			message: 'found no path for Prettier to check'
		})
	);
	// Signals are reported on POSIX hosts only.
	if (process.platform === 'win32') return;
	write('a.js', CLEAN);
	fs.rmSync(path.join(root, '.prettierrc'));
	write('.prettierrc.cjs', "process.kill(process.pid, 'SIGTERM');\n");
	const printed = [];
	const { error } = console;
	console.error = (line) => printed.push(line);
	try {
		assert.equal(await format.prettierTree('--check', { root }), 1);
	} finally {
		console.error = error;
	}
	assert.ok(printed.includes('[format] prettier stopped by SIGTERM'), printed.join('\n'));
}

/** How the tree is shared between the processes of the whole-tree check. */
function sharing() {
	/** The groups of a tree of files of the given sizes. */
	const groups = (count, sizes, more = () => {}) => {
		let found;
		withScratchRepository((repo) => {
			for (const [file, size] of Object.entries(sizes)) repo.write(file, 'x'.repeat(size));
			repo.git('add', '-A');
			more(repo);
			found = format.prettierGroups(count, { root: repo.root });
		});
		return found;
	};
	assert.deepEqual(groups(4, {}), []);
	assert.deepEqual(groups(4, { 'a.js': 1 }), [['a.js']]);
	// Each type weighs its own cost per byte: two equal weights share by name.
	const costs = { yml: 2, yaml: 2, js: 3, cjs: 3, mjs: 3, ts: 3, md: 5, css: 8, html: 8 };
	const weighs = (anchor, size, other) => {
		assert.deepEqual(groups(2, { [anchor]: size, [other]: 10 }), [[anchor], [other]], other);
		assert.deepEqual(groups(2, { [anchor]: size - 1, [other]: 10 }), [[other], [anchor]], other);
	};
	for (const [extension, cost] of Object.entries({ ...costs, svelte: 9 }))
		weighs('a.json', 10 * cost, `b.${extension}`);
	for (const extension of ['json', 'jsonc']) weighs('a.yml', 5, `b.${extension}`);
	// Heaviest first, then each group in name order.
	assert.deepEqual(groups(2, { 'a.json': 1, 'b.json': 5, 'c.json': 10 }), [
		['c.json'],
		['a.json', 'b.json']
	]);
	assert.deepEqual(groups(1, { 'a.txt': 1, 'm.json': 5, 'z.json': 10 }), [
		['a.txt', 'm.json', 'z.json']
	]);
	// A file no formatter owns weighs nothing and joins the lightest group.
	assert.deepEqual(groups(2, { 'a.json': 10, 'b.json': 10, 'c.txt': 90, 'd.txt': 90 }), [
		['a.json', 'c.txt', 'd.txt'],
		['b.json']
	]);
	// A folder heavier than a sixteenth of the work (1455 / 16) is opened.
	const sizes = { 'big.json': 1274, 'kept/a.json': 45, 'kept/b.json': 45, 'n.txt': 900 };
	assert.deepEqual(groups(2, { ...sizes, 'open/a.json': 46, 'open/b.json': 45 }), [
		['big.json'],
		['kept', 'n.txt', 'open/a.json', 'open/b.json']
	]);
	// A folder of exactly a sixteenth (1440 / 16 = 90) stays whole.
	assert.deepEqual(
		groups(2, { ...sizes, 'big.json': 1259, 'open/a.json': 46, 'open/b.json': 45 }),
		[['big.json'], ['kept', 'n.txt', 'open/a.json', 'open/b.json']]
	);
	// A tracked file deleted from the checkout weighs nothing.
	assert.deepEqual(
		groups(2, { 'a.json': 8, 'd/gone.svelte': 1 }, (repo) => repo.remove('d/gone.svelte')),
		[['a.json'], ['d']]
	);
	// Neither a repository folder, installed packages nor a link is walked.
	const walked = groups(1, { 'z.js': 1, 'deep/er/a.js': 9 }, (repo) => {
		repo.write('node_modules/x/a.js', '');
		for (const folder of ['.hg', '.jj', '.sl', '.svn']) repo.write(`${folder}/a.js`, '');
		fs.symlinkSync(path.join(repo.root, 'deep'), path.join(repo.root, 'link'), 'junction');
	});
	assert.deepEqual(walked, [['deep/er/a.js', 'z.js']]);
}

(async () => {
	try {
		await commandLine();
		await onCheckout(changedFiles);
		await onCheckout(stagedFiles);
		await onCheckout(wholeTree);
		await onCheckout(javaTree);
		await onCheckout(brokenRuns);
		sharing();
		console.log('format entry point: ok');
	} finally {
		fs.rmSync(tools, { recursive: true, force: true });
	}
})().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
