// tools/test/test-format-gate.cjs

/**
 * ==============================================================================
 * MODULE: Formatting Gate Guard
 * DESCRIPTION:
 * Pins how the repository keeps one format per language: Prettier for
 * JavaScript, Svelte, CSS, HTML, JSON, Markdown and YAML, Ruff for Python,
 * both through {tools.lint}/format.cjs.
 *
 * FEATURES & RATIONALE:
 * 1. Enforced twice: the pre-commit hook formats the staged files, and CI
 *    checks the whole tree with the Ruff release format.cjs pins, so a commit
 *    made without the hook still cannot land unformatted.
 * 2. Generated output stays out: every output {tools.build}/generators/generators.cjs
 *    declares with a Prettier extension is ignored, or reformatting it would
 *    break the generator drift gate.
 * 3. Stable output: formatting the staged files of a scratch repository twice
 *    changes nothing the second time, and a partially staged file is refused.
 * ==============================================================================
 */

'use strict';

const { REPO_ROOT: ROOT, expand: repoPath, abs: repoAbs } = require('#paths');
const { readSpelled } = require('./lib/spelled-paths.cjs');

// A hook's GIT_DIR / GIT_INDEX_FILE must not reach a fixture repository's git calls.
require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();

const assert = require('assert');
const { plantPaths } = require('./lib/planted-paths.cjs');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');
const pipeline = require('./ci-pipeline.cjs');
const laneNeeds = require('./lib/ci-lane-needs.cjs');

const read = (relative) => fs.readFileSync(path.join(ROOT, relative), 'utf8');

const Format = require(repoAbs('tools.lint', 'format.cjs'));
const { allOutputs } = require(repoAbs('tools.build', 'generators/generators.cjs'));

let failures = 0;
function check(name, fn) {
	try {
		fn();
		console.log(`  ok  ${name}`);
	} catch (err) {
		failures += 1;
		console.error(`  FAIL ${name}\n       ${err.message}`);
	}
}

console.log('Formatting gate');

check('the pre-commit hook formats the staged files before the convention lint', () => {
	const hook = readSpelled(path.join(ROOT, '.husky/pre-commit'));
	const format = hook.indexOf(repoPath('node {tools.lint}/format.cjs --staged'));
	assert.ok(format >= 0, 'the hook does not run format.cjs --staged');
	assert.ok(format < hook.indexOf(repoPath('node {tools.lint}/lint-conventions.js')));
});

check('the module loads where Prettier cannot be resolved', () => {
	// The planner requires format.cjs, and the registration gates run the planner
	// from fixture copies of tools/ that have no node_modules.
	const fixture = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-format-load-'));
	try {
		const copy = path.join(fixture, repoPath('{tools.lint}'), 'format.cjs');
		fs.mkdirSync(path.dirname(copy), { recursive: true });
		fs.copyFileSync(repoAbs('tools.lint', 'format.cjs'), copy);
		plantPaths(fixture);
		const env = { ...process.env };
		delete env.NODE_PATH;
		const loaded = spawnSync(
			process.execPath,
			['-e', `console.log(require(${JSON.stringify(copy)}).RUFF_VERSION)`],
			{ cwd: fixture, encoding: 'utf8', env }
		);
		assert.strictEqual(loaded.status, 0, loaded.stderr);
		assert.strictEqual(loaded.stdout.trim(), Format.RUFF_VERSION);
	} finally {
		fs.rmSync(fixture, { recursive: true, force: true });
	}
});

/** Pin the genuine reusable Common step, including its unsuppressed exit status. */
function checkCiFormatting(body) {
	const step = pipeline.step(body, 'Check formatting');
	assert.strictEqual(pipeline.stepField(step, 'if'), null);
	assert.strictEqual(pipeline.stepField(step, 'continue-on-error'), null);
	assert.deepStrictEqual(pipeline.runOf(step), [
		repoPath(
			'python3 -m pip install --disable-pip-version-check "ruff==$(node {tools.lint}/format.cjs --ruff-version)"'
		),
		repoPath('node {tools.lint}/format.cjs --check')
	]);
}

check('CI installs the pinned Ruff and checks the whole tree', () => {
	const owner = pipeline.locate('prepare-common');
	assert.strictEqual(owner.file, repoPath('{github.workflows}/ci.yml'));
	for (const id of ['core', 'windows', 'macos', 'linux'])
		assert.deepStrictEqual(pipeline.needsOf(pipeline.job(id)), laneNeeds(id));
	assert.strictEqual(
		pipeline.field(pipeline.job('core'), 'uses'),
		repoPath('./{github.workflows}/ci-common.yml')
	);
	checkCiFormatting(owner.body);
	for (const [from, to] of [
		[
			repoPath('node {tools.lint}/format.cjs --check'),
			repoPath('node {tools.lint}/format.cjs --write')
		],
		[repoPath('ruff==$(node {tools.lint}/format.cjs --ruff-version)'), 'ruff==0.0.0'],
		['name: Check formatting', 'name: Omitted formatting'],
		['name: Check formatting', 'name: Check formatting\n        if: false'],
		['name: Check formatting', 'name: Check formatting\n        continue-on-error: true']
	]) {
		const changed = owner.body.replace(from, to);
		assert.notStrictEqual(changed, owner.body);
		assert.throws(() => checkCiFormatting(changed));
	}
	assert.match(Format.RUFF_VERSION, /^\d+\.\d+\.\d+$/);
});

check('npm scripts go through format.cjs', () => {
	const scripts = JSON.parse(read('package.json')).scripts;
	assert.strictEqual(scripts.format, repoPath('node ./{tools.lint}/format.cjs --write'));
	assert.strictEqual(scripts['format:check'], repoPath('node ./{tools.lint}/format.cjs --check'));
});

check('Ruff is configured at the Prettier width', () => {
	const pyproject = read('pyproject.toml');
	const prettier = JSON.parse(read('.prettierrc'));
	assert.ok(pyproject.includes(`line-length = ${prettier.printWidth}`));
	assert.ok(pyproject.includes('**/_generated/**') && pyproject.includes('**/vendor/**'));
});

check('every generated output Prettier would format is ignored', () => {
	const ignore = read('.prettierignore')
		.split('\n')
		.map((line) => line.trim())
		.filter((line) => line && !line.startsWith('#'));
	assert.ok(ignore.includes('**/_generated/') && ignore.includes('**/vendor/'));
	const outputs = new Set(allOutputs());
	// A folder entry may cover a package mount (manifest/paths.json mounts),
	// whose generator owns every file of the folder: it counts for a generated
	// output only when no tracked file under it is hand-written. A leading **/
	// keeps the driver tree's folder name out of the entry.
	const underFolder = (folder, file) =>
		folder.startsWith('**/')
			? ('/' + file).includes('/' + folder.slice(3))
			: file.startsWith(folder);
	const folders = ignore.filter((line) => /^(?:\*\*\/)?[^*!/][^*]*\/$/.test(line));
	// A **/ file entry names one generated file without its driver tree, as
	// Prettier reads it: the file at that path below any folder.
	const anywhereFiles = ignore.filter((line) => /^\*\*\/[^*!]+[^/]$/.test(line));
	for (const entry of anywhereFiles)
		assert.ok(
			[...outputs].some((output) => ('/' + output).endsWith('/' + entry.slice(3))),
			`${entry} in .prettierignore names no generated output`
		);
	const coverFolders = folders.filter((folder) => {
		if (![...outputs].some((output) => underFolder(folder, output))) return false;
		const tracked = spawnSync('git', ['ls-files', '--', `:(glob)${folder}**`], {
			maxBuffer: 64 * 1024 * 1024,
			cwd: ROOT,
			encoding: 'utf8'
		});
		assert.equal(tracked.status, 0, tracked.stderr);
		const handWritten = tracked.stdout
			.split('\n')
			.filter((file) => file && Format.PRETTIER_EXTENSIONS.has(path.extname(file)))
			.filter((file) => !outputs.has(file) && !file.split('/').includes('_generated'));
		assert.ok(tracked.stdout.trim() !== '', `${folder} in .prettierignore names no tracked file`);
		assert.deepEqual(handWritten, [], `${folder} in .prettierignore hides hand-written files`);
		return true;
	});
	for (const output of outputs) {
		if (!Format.PRETTIER_EXTENSIONS.has(path.extname(output))) continue;
		const ignored =
			ignore.includes(output) ||
			anywhereFiles.some((entry) => ('/' + output).endsWith('/' + entry.slice(3))) ||
			output.split('/').includes('_generated') ||
			coverFolders.some((folder) => underFolder(folder, output));
		assert.ok(ignored, `${output} is generated but not in .prettierignore`);
	}
});

check('--staged formats staged files once, re-stages them, and refuses partial staging', () => {
	const repo = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-format-'));
	const git = (...args) => {
		const result = spawnSync('git', args, { cwd: repo, encoding: 'utf8' });
		assert.strictEqual(result.status, 0, `git ${args.join(' ')}: ${result.stderr}`);
		return result.stdout;
	};
	try {
		git('init', '-q');
		git('config', 'user.email', 'test@example.invalid');
		git('config', 'user.name', 'test');
		for (const file of ['.prettierrc', '.prettierignore']) {
			fs.copyFileSync(path.join(ROOT, file), path.join(repo, file));
		}
		fs.symlinkSync(path.join(ROOT, 'node_modules'), path.join(repo, 'node_modules'), 'junction');
		fs.mkdirSync(path.join(repo, repoPath('{tools.lint}')), { recursive: true });
		plantPaths(repo);
		fs.copyFileSync(
			repoAbs('tools.lint', 'format.cjs'),
			path.join(repo, repoPath('{tools.lint}'), 'format.cjs')
		);
		fs.writeFileSync(path.join(repo, 'a.js'), 'const  x = {a:1}\n');
		git('add', 'a.js');
		const run = () =>
			spawnSync(process.execPath, [repoPath('{tools.lint}/format.cjs'), '--staged'], {
				cwd: repo,
				encoding: 'utf8'
			});
		const first = run();
		assert.strictEqual(first.status, 0, first.stderr);
		const formatted = git('show', ':a.js');
		assert.strictEqual(
			formatted,
			'const x = { a: 1 };\n',
			'the index must hold the formatted file'
		);
		assert.strictEqual(fs.readFileSync(path.join(repo, 'a.js'), 'utf8'), formatted);
		assert.strictEqual(run().status, 0);
		assert.strictEqual(git('show', ':a.js'), formatted, 'a second pass must change nothing');

		fs.writeFileSync(path.join(repo, 'a.js'), 'const x = { a: 2 };\n');
		const partial = run();
		assert.notStrictEqual(partial.status, 0, 'a partially staged file must be refused');
		assert.match(partial.stderr, /a\.js/);
	} finally {
		fs.rmSync(repo, { recursive: true, force: true });
	}
});

check('the parallel whole-tree check covers what Prettier covers for "."', () => {
	const repo = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-format-tree-'));
	const git = (...args) => {
		const result = spawnSync('git', args, { cwd: repo, encoding: 'utf8' });
		assert.strictEqual(result.status, 0, `git ${args.join(' ')}: ${result.stderr}`);
	};
	const write = (relative, text) => {
		fs.mkdirSync(path.dirname(path.join(repo, relative)), { recursive: true });
		fs.writeFileSync(path.join(repo, relative), text);
	};
	try {
		git('init', '-q');
		for (const file of ['.prettierrc', '.prettierignore'])
			fs.copyFileSync(path.join(ROOT, file), path.join(repo, file));
		fs.symlinkSync(path.join(ROOT, 'node_modules'), path.join(repo, 'node_modules'), 'junction');
		plantPaths(repo);
		write(repoPath('{tools.lint}/format.cjs'), read(repoPath('{tools.lint}/format.cjs')));
		write('.gitignore', 'node_modules\n');
		const clean = 'const x = { a: 1 };\n';
		// Enough paths for several groups, with one unformatted file at three depths.
		for (let index = 0; index < 24; index++) write(`pkg${index}/inner/f.js`, clean);
		write('pkg3/inner/deep/bad.js', 'const  x = {a:1}\n');
		write(repoPath('{github}/bad.yml'), 'a:   1\n');
		write('top.json', '{"a":1}\n');
		write('notes.txt', 'not   a Prettier file\n');
		write('pkg5/_generated/skipped.js', 'const  ignored = {a:1}\n');
		write('node_modules_shadow/ok.js', clean);
		git('add', '-A');
		assert.ok(Format.prettierGroups && Format.prettierTree, 'format.cjs exposes its tree check');
		const tree = (mode) =>
			spawnSync(
				process.execPath,
				[
					'-e',
					`require('./${repoPath('{tools.lint}')}/format.cjs').prettierTree('${mode}').then((status) => process.exit(status))`
				],
				{ cwd: repo, encoding: 'utf8' }
			);
		const checked = tree('--check');
		assert.strictEqual(checked.status, 1, 'an unformatted file in any group fails the check');
		const report = checked.stdout + checked.stderr;
		for (const bad of ['pkg3/inner/deep/bad.js', repoPath('{github}/bad.yml'), 'top.json'])
			assert.ok(report.includes(bad), `${bad} is reported: ${report}`);
		for (const quiet of ['notes.txt', 'skipped.js', 'f.js'])
			assert.ok(!report.includes(quiet), `${quiet} is not reported`);
		assert.strictEqual(tree('--write').status, 0);
		assert.strictEqual(tree('--check').status, 0, 'the written tree passes');
		assert.strictEqual(
			fs.readFileSync(path.join(repo, 'pkg5/_generated/skipped.js'), 'utf8'),
			'const  ignored = {a:1}\n',
			'an ignored file is never rewritten'
		);
	} finally {
		fs.rmSync(repo, { recursive: true, force: true });
	}
});

if (failures > 0) {
	console.error(`\n${failures} formatting gate check(s) failed.`);
	process.exit(1);
}
console.log('\nAll formatting gate checks passed.');
