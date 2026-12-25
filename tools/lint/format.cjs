// tools/lint/format.cjs

/**
 * ==============================================================================
 * MODULE: Repository Formatter
 * DESCRIPTION:
 * The one entry point that formats, or checks the format of, every file a
 * canonical formatter owns: Prettier for JavaScript, Svelte, CSS, HTML, JSON,
 * Markdown and YAML (.prettierrc, .prettierignore), Ruff for Python
 * (pyproject.toml [tool.ruff]). CI runs --check, the pre-commit hook --staged.
 *
 * FEATURES & RATIONALE:
 * 1. One Ruff version: formatting output changes between Ruff releases, so the
 *    pin lives here (--ruff-version prints it for CI) and a different Ruff on
 *    PATH is refused instead of producing a diff CI would reject.
 * 2. Staged files only in the hook: the commit carries the formatted bytes and
 *    no unrelated working-tree file is rewritten. A file with unstaged changes
 *    is refused, since re-staging it would commit those changes too.
 * 3. Ignore files are honoured for explicit paths too (Prettier reads
 *    .prettierignore; Ruff gets --force-exclude), so generated and vendored
 *    files are never formatted.
 *
 * 4. --check-changed checks only the files verify-change names in
 *    VERIFY_CHANGE_SCOPE, so a pre-push run does not re-read the whole tree.
 * 5. Every command takes its checkout and its Ruff command from a context, so
 *    the tests run it on planted trees.
 * USAGE:  node tools/lint/format.cjs --check | --check-changed | --write | --staged | --ruff-version
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawn, spawnSync } = require('child_process');

const ROOT = path.resolve(__dirname, '..', '..');

// Ruff release whose output the repository is formatted with
const RUFF_VERSION = '0.15.8';

/** The checkout, the Ruff command and the environment of a run. */
const CONTEXT = Object.freeze({ root: ROOT, ruff: ['ruff'], env: process.env });
// The tracked paths of the repository do not fit the default 1 MiB.
const LISTING_BYTES = 64 * 1024 * 1024;

// Extensions Prettier formats in this repository
const PRETTIER_EXTENSIONS = new Set([
	'.js',
	'.cjs',
	'.mjs',
	'.ts',
	'.svelte',
	'.css',
	'.html',
	'.json',
	'.jsonc',
	'.md',
	'.yml',
	'.yaml'
]);

/**
 * Resolved, not joined to ROOT: a worktree has no node_modules of its own and
 * reaches the main checkout's through NODE_PATH. Resolved on use, not on load:
 * the verification planner imports this module's tables from fixture copies of
 * the tools that have no node_modules at all, and never runs Prettier there.
 */
function prettierBin() {
	return require.resolve('prettier/bin/prettier.cjs');
}

function run(command, args, root) {
	const result = spawnSync(command, args, { cwd: root, stdio: 'inherit' });
	if (result.error) throw new Error(`${command} could not run: ${result.error.message}`);
	return result.status;
}

/** The NUL-terminated paths a Git command lists. */
function gitList(args, root) {
	const result = spawnSync('git', args, { cwd: root, encoding: 'utf8', maxBuffer: LISTING_BYTES });
	if (result.status !== 0)
		throw new Error(`git ${args.join(' ')} failed: ${result.stderr?.trim()}`);
	return result.stdout.split('\0').slice(0, -1);
}

/** Fails unless the Ruff command is the pinned release. */
function requireRuff([command, ...before]) {
	const probe = spawnSync(command, [...before, '--version'], { encoding: 'utf8' });
	if (probe.error) {
		throw new Error(
			`Ruff is not installed. Install the pinned release: pip install ruff==${RUFF_VERSION} (or uv tool install ruff@${RUFF_VERSION}).`
		);
	}
	const found = probe.stdout.trim().split(/\s+/)[1];
	if (found !== RUFF_VERSION) {
		throw new Error(
			`Ruff ${found} is installed, the repository is formatted with Ruff ${RUFF_VERSION}: pip install ruff==${RUFF_VERSION}.`
		);
	}
}

function prettier(args, root) {
	return run(process.execPath, [prettierBin(), ...args], root);
}

/**
 * Formats the given files in place with the repository's Prettier, through
 * Node itself: on Windows the node_modules/.bin shim is a .cmd file, which
 * Node refuses to spawn without a shell. Throws when Prettier fails.
 */
function prettierWrite(paths, root = ROOT) {
	const status = prettier(['--write', '--log-level', 'warn', '--', ...paths], root);
	if (status !== 0)
		throw new Error(`prettier --write failed (status ${status}) on ${paths.join(', ')}`);
}

// Prettier formats one file at a time. The whole-tree check took most of the
// CI formatting job, which every lane waits for, so the tree is split into
// disjoint path groups that separate processes check at once.
const MAX_PRETTIER_WORKERS = 4;
// Directories Prettier never expands into from '.'; skipping them keeps the
// groups equal to what '.' would cover.
const PRETTIER_SKIPPED_DIRECTORIES = new Set(['.git', '.sl', '.svn', '.hg', '.jj', 'node_modules']);
// Relative Prettier time per byte, measured on this tree, for balancing only.
const PRETTIER_BYTE_COST = {
	'.json': 1,
	'.jsonc': 1,
	'.yml': 2,
	'.yaml': 2,
	'.js': 3,
	'.cjs': 3,
	'.mjs': 3,
	'.ts': 3,
	'.md': 5,
	'.css': 8,
	'.html': 8,
	'.svelte': 9
};

/** Sorts names by UTF-16 code units, independent of the locale. */
const byName = (a, b) => (a < b ? -1 : a > b ? 1 : 0);

/** Lists one directory's entries Prettier's expansion of '.' would enter. */
function prettierEntries(root, relative) {
	return fs
		.readdirSync(path.join(root, relative), { withFileTypes: true })
		.filter(
			// A symbolic link is neither: Prettier does not follow one.
			(entry) =>
				(entry.isFile() || entry.isDirectory()) && !PRETTIER_SKIPPED_DIRECTORIES.has(entry.name)
		)
		.map((entry) => ({
			path: relative === '.' ? entry.name : `${relative}/${entry.name}`,
			directory: entry.isDirectory()
		}))
		.sort((a, b) => byName(a.path, b.path));
}

/**
 * Splits the tree into at most `count` groups of paths whose expansions
 * together equal Prettier's expansion of '.'. A directory heavier than a
 * fraction of the work is replaced by its entries, so no single directory
 * becomes one worker's whole load. The work is the cost-weighted size of
 * the tracked files Prettier owns; it only balances groups, never selects files.
 */
function prettierGroups(count, { root = ROOT } = {}) {
	const work = new Map();
	for (const file of gitList(['ls-files', '-z'], root)) {
		if (!PRETTIER_EXTENSIONS.has(path.extname(file))) continue;
		// A tracked file deleted in the working tree is no work for Prettier.
		const size =
			(fs.statSync(path.join(root, file), { throwIfNoEntry: false })?.size ?? 0) *
			PRETTIER_BYTE_COST[path.extname(file)];
		const parts = file.split('/');
		for (let depth = 1; depth <= parts.length; depth++) {
			const prefix = parts.slice(0, depth).join('/');
			work.set(prefix, (work.get(prefix) ?? 0) + size);
		}
	}
	const total = [...work.keys()]
		.filter((key) => !key.includes('/'))
		.reduce((sum, key) => sum + work.get(key), 0);
	const limit = total / (count * 8);
	const units = [];
	const pending = prettierEntries(root, '.');
	while (pending.length > 0) {
		const entry = pending.shift();
		if (entry.directory && (work.get(entry.path) ?? 0) > limit)
			pending.push(...prettierEntries(root, entry.path));
		else units.push(entry.path);
	}
	const groups = Array.from({ length: Math.min(count, units.length) }, () => ({
		load: 0,
		units: []
	}));
	const weight = (unit) => work.get(unit) ?? 0;
	const ordered = [...units].sort((a, b) => weight(b) - weight(a) || byName(a, b));
	for (const unit of ordered) {
		const lightest = groups.reduce((best, group) => (group.load < best.load ? group : best));
		lightest.load += weight(unit);
		lightest.units.push(unit);
	}
	return groups.map((group) => group.units.sort(byName));
}

/**
 * Runs Prettier over the whole tree in parallel groups. Output is buffered and
 * printed group by group in a fixed order, so a failure reads the same on
 * every run; the status is non-zero when any group reports a difference.
 */
async function prettierTree(mode, { root = ROOT } = {}) {
	const workers = Math.min(MAX_PRETTIER_WORKERS, os.availableParallelism());
	const groups = prettierGroups(workers, { root });
	if (groups.length === 0) throw new Error('found no path for Prettier to check');
	const bin = prettierBin();
	const results = await Promise.all(
		groups.map(
			(units) =>
				new Promise((resolve, reject) => {
					const child = spawn(
						process.execPath,
						[
							bin,
							mode,
							'--log-level',
							'warn',
							// Explicit top-level files of other types are skipped, as '.'
							// skips them, and a group whose paths are all ignored is empty.
							'--ignore-unknown',
							'--no-error-on-unmatched-pattern',
							'--',
							...units
						],
						{ cwd: root, stdio: ['ignore', 'pipe', 'pipe'] }
					);
					const output = [];
					child.stdout.on('data', (chunk) => output.push(['stdout', chunk]));
					child.stderr.on('data', (chunk) => output.push(['stderr', chunk]));
					child.on('error', (error) =>
						reject(new Error(`prettier could not run: ${error.message}`))
					);
					child.on('close', (status, signal) => resolve({ status, signal, output }));
				})
		)
	);
	let failed = false;
	for (const { status, signal, output } of results) {
		for (const [stream, chunk] of output) process[stream].write(chunk);
		if (status !== 0) failed = true;
		if (signal) console.error(`[format] prettier stopped by ${signal}`);
	}
	return failed ? 1 : 0;
}

function ruff(args, { root, ruff: command }) {
	requireRuff(command);
	const [program, ...before] = command;
	return run(program, [...before, ...args], root);
}

/** Formats the whole tree, or only checks it. */
async function all(check, context) {
	const prettierStatus = await prettierTree(check ? '--check' : '--write', context);
	const ruffStatus = ruff(check ? ['format', '--check', '.'] : ['format', '.'], context);
	if (prettierStatus !== 0 || ruffStatus !== 0) {
		console.error(
			check ? 'Formatting differs: run npm run format.' : 'Formatting failed (see above).'
		);
		return 1;
	}
	return 0;
}

/**
 * Checks the format of the files a verify-change run names in its scope file
 * (VERIFY_CHANGE_SCOPE, NUL-terminated paths); deleted files are skipped.
 * @returns {number} Exit status.
 */
function changed(context) {
	const scope = context.env.VERIFY_CHANGE_SCOPE;
	if (!scope) throw new Error('--check-changed requires VERIFY_CHANGE_SCOPE, set by verify-change');
	const listed = fs
		.readFileSync(scope, 'utf8')
		.split('\0')
		.filter((file) => file && fs.existsSync(path.join(context.root, file)));
	const pretty = listed.filter((file) => PRETTIER_EXTENSIONS.has(path.extname(file)));
	const python = listed.filter((file) => path.extname(file) === '.py');
	const prettierStatus =
		pretty.length === 0
			? 0
			: prettier(
					[
						'--check',
						'--log-level',
						'warn',
						'--ignore-unknown',
						'--no-error-on-unmatched-pattern',
						'--',
						...pretty
					],
					context.root
				);
	const ruffStatus =
		python.length === 0
			? 0
			: ruff(['format', '--check', '--force-exclude', '--', ...python], context);
	console.log(
		`[format] checked ${pretty.length} Prettier and ${python.length} Ruff file(s) of this change.`
	);
	if (prettierStatus !== 0 || ruffStatus !== 0) {
		console.error('Formatting differs: run npm run format.');
		return 1;
	}
	return 0;
}

/** Formats the staged files the formatters own and stages the result. */
function staged(context) {
	const { root } = context;
	const listed = gitList(
		['diff', '--cached', '--name-only', '-z', '--diff-filter=ACMR', '--'],
		root
	);
	const pretty = listed.filter((file) => PRETTIER_EXTENSIONS.has(path.extname(file)));
	const python = listed.filter((file) => path.extname(file) === '.py');
	const owned = [...pretty, ...python];
	if (owned.length === 0) return 0;

	const unstaged = new Set(gitList(['diff', '--name-only', '-z', '--', ...owned], root));
	const partial = owned.filter((file) => unstaged.has(file));
	if (partial.length > 0) {
		console.error(
			'[format] These staged files also have unstaged changes; formatting them would stage those too:'
		);
		for (const file of partial) console.error(`  ${file}`);
		console.error('[format] Stage or discard the rest of each file, then commit again.');
		return 1;
	}

	if (
		pretty.length > 0 &&
		prettier(['--write', '--log-level', 'warn', '--ignore-unknown', '--', ...pretty], root) !== 0
	) {
		return 1;
	}
	if (
		python.length > 0 &&
		ruff(['format', '--force-exclude', '--quiet', '--', ...python], context) !== 0
	) {
		return 1;
	}
	gitList(['add', '--', ...owned], root);
	return 0;
}

/**
 * Runs one command.
 * @param {string[]} args The command line.
 * @param {{root?: string, ruff?: string[], env?: object}} [input] The checkout, the Ruff command
 *   and the environment; this repository's by default.
 * @returns {number|Promise<number>} The exit status.
 */
function main(args, input = {}) {
	const context = { ...CONTEXT, ...input };
	switch (args.join(' ')) {
		case '--check':
			return all(true, context);
		case '--write':
			return all(false, context);
		case '--staged':
			return staged(context);
		case '--check-changed':
			return changed(context);
		case '--ruff-version':
			process.stdout.write(`${RUFF_VERSION}\n`);
			return 0;
		default:
			console.error(
				'usage: node tools/lint/format.cjs --check | --check-changed | --write | --staged | --ruff-version'
			);
			return 1;
	}
}

if (require.main === module) {
	Promise.resolve()
		.then(() => main(process.argv.slice(2)))
		.then(
			(status) => {
				process.exitCode = status;
			},
			(err) => {
				console.error(`[format] ${err.message}`);
				process.exitCode = 1;
			}
		);
}

module.exports = {
	RUFF_VERSION,
	PRETTIER_EXTENSIONS,
	main,
	prettierGroups,
	prettierTree,
	prettierWrite
};
