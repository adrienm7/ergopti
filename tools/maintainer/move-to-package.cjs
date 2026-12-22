// tools/maintainer/move-to-package.cjs

/**
 * ==============================================================================
 * MODULE: Package Move
 * DESCRIPTION:
 * Moves a feature of the app tree into its package and leaves
 * a module mount at each old folder (restructure plan section 9.12), from a
 * prepared folder that holds the move as data:
 *   move.json   the path id, the package folder, the folders to move and the
 *               module.json fields the package declares;
 *   README.md   the package's README;
 *   competitors.json  for a user-facing package (manifest/competitors.schema.json).
 * The move is prepared while branches still edit the feature, then applied to
 * the dev of the day in minutes. move-folder.cjs moves a folder whose readers
 * follow; this tool moves code whose readers keep the old path.
 *
 * FEATURES & RATIONALE:
 * 1. Mechanical: the moved files are byte-identical; everything written besides
 *    is derived from move.json, so the same prepared move gives the same
 *    result on any later dev.
 * 2. Complete: a file under a moved folder that no rule takes stops the move,
 *    so a file a branch added since the preparation is never left behind.
 * 3. One commit: the tree is whole only once the mounts are written, and
 *    `git log --follow` crosses the move without a separate rename commit.
 * 4. Fail fast before any write: an unknown path id, a dirty source, an
 *    existing package or two files landing on one path.
 *
 * MOVE RULES (move.json `moves`): { from, to, only?, except? }. `from` is a
 * folder or a file of the app tree, `to` its place inside the package; `only`
 * and `except` are globs relative to `from` that split a mixed folder, whose
 * parts are then mounted back merged.
 *
 * USAGE:
 *   node move-to-package.cjs <prepared folder>            # dry run
 *   node move-to-package.cjs <prepared folder> --apply
 *
 * --apply stages exactly what it wrote and commits nothing.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const modules = require('../lib/modules.cjs');
const { globToRegExp } = require('../lib/literal-ratchet.cjs');
const { gitPaths } = require('../lib/git-paths.cjs');
const { mountList } = require('../build/build-module-mounts.cjs');

const ROOT = repoPaths.REPO_ROOT;
const MOVE_FILE = 'move.json';
const README_FILE = 'README.md';
/** Prepared files copied to the package root when present. */
const OPTIONAL_FILES = Object.freeze(['competitors.json']);

/**
 * Assigns every tracked file of the moved folders its place in the package.
 * @param {{from: string, to: string, only?: string[], except?: string[]}[]} moves
 *   The expanded rules, `to` relative to the package.
 * @param {string} dir The package folder.
 * @param {string[]} tracked Repository-relative tracked files.
 * @returns {{from: string, to: string}[]} One entry per file, sorted by source.
 * @throws {Error} When a rule takes nothing, or a file has no or two places.
 */
function assignFiles(moves, dir, tracked) {
	const targets = new Map();
	const owners = new Map();
	for (const move of moves) {
		const matches = (globs, rel) => globs.some((glob) => globToRegExp(glob).test(rel));
		let taken = 0;
		for (const file of tracked) {
			if (file !== move.from && !file.startsWith(`${move.from}/`)) continue;
			const rel = file.slice(move.from.length + 1);
			if (move.only && !matches(move.only, rel)) continue;
			if (move.except && matches(move.except, rel)) continue;
			if (targets.has(file)) throw new Error(`${file}: taken by two move rules.`);
			const to = [dir, move.to, rel].filter(Boolean).join('/');
			if (owners.has(to)) throw new Error(`${file} and ${owners.get(to)} both land on ${to}.`);
			targets.set(file, to);
			owners.set(to, file);
			taken++;
		}
		if (!taken) throw new Error(`the move of ${move.from} takes no tracked file.`);
	}
	for (const file of tracked)
		if (!targets.has(file) && moves.some((move) => file.startsWith(`${move.from}/`)))
			throw new Error(`${file}: no move rule takes it.`);
	return [...targets]
		.map(([from, to]) => ({ from, to }))
		.sort((a, b) => (a.from < b.from ? -1 : 1));
}

/**
 * The mounts that serve the old folders: one per moved folder, the parts of a
 * split folder merged in rule order.
 * @param {{from: string, to: string}[]} moves The rules as written (templates kept).
 * @param {string} id The package's path id.
 * @returns {{to: string, from: string[]}[]} Manifest entries.
 */
function mountsOf(moves, id) {
	const mounts = new Map();
	for (const { from, to } of moves) {
		if (!mounts.has(from)) mounts.set(from, []);
		mounts.get(from).push(`{${id}}/${to}`);
	}
	return [...mounts].map(([to, from]) => ({ to, from }));
}

/**
 * Points prose at the package: every moved file, and every moved folder that
 * was not split, named by its full path or from its app folder (`_shared/…`,
 * `windows/…`), as the READMEs and the memory write them.
 * @param {string} text A Markdown text.
 * @param {{from: string, to: string}[]} files The file moves.
 * @param {{from: string, to: string}[]} folders The whole-folder moves.
 * @param {string} appDir The app folder the short form starts from.
 * @returns {string} The rewritten text.
 */
function rewriteProse(text, files, folders, appDir) {
	const map = new Map();
	for (const { from, to } of [...folders, ...files]) {
		map.set(from, to);
		if (from.startsWith(`${appDir}/`)) map.set(from.slice(appDir.length + 1), to);
	}
	const names = [...map.keys()].filter((name) => text.includes(name));
	if (!names.length) return text;
	names.sort((a, b) => b.length - a.length);
	const alternatives = names.map((s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('|');
	// Whole paths only: neither the tail of a longer path nor the head of a longer name.
	const pattern = new RegExp(`(?<![\\w@$.\\-/])(?:${alternatives})(?![\\w-]|\\.\\w)`, 'g');
	return text.replace(pattern, (name) => map.get(name));
}

/**
 * Gives moved files their counts in a ratchet baseline.
 * @param {object} body A baseline with a `files` table keyed by path.
 * @param {Map<string, string>} moved Old path to new path.
 * @returns {object | null} The new baseline, or null when no key moved.
 */
function rekey(body, moved) {
	if (!body.files || !Object.keys(body.files).some((key) => moved.has(key))) return null;
	const before = Object.keys(body.files);
	const sorted = before.every((key, index) => !index || before[index - 1] < key);
	const entries = before.map((key) => [moved.get(key) ?? key, body.files[key]]);
	if (sorted) entries.sort(([a], [b]) => (a < b ? -1 : 1));
	return { ...body, files: Object.fromEntries(entries) };
}

/**
 * Reads and checks a prepared move.
 * @param {string} folder The prepared folder.
 * @returns {object} The parsed move, with its README text.
 */
function readMove(folder) {
	const move = JSON.parse(fs.readFileSync(path.join(folder, MOVE_FILE), 'utf8'));
	for (const key of ['id', 'dir', 'moves', 'module'])
		if (!move[key]) throw new Error(`${MOVE_FILE}: missing "${key}".`);
	return { ...move, readme: fs.readFileSync(path.join(folder, README_FILE), 'utf8') };
}

/**
 * Runs a command in the repository and stops on its failure.
 * @param {string} command The program.
 * @param {string[]} args Its arguments.
 * @returns {string} Its output.
 */
function run(command, args) {
	const done = spawnSync(command, args, {
		cwd: ROOT,
		encoding: 'utf8',
		maxBuffer: 64 * 1024 * 1024
	});
	if (done.error) throw done.error;
	if (done.status !== 0)
		throw new Error(
			`${command} ${args.slice(0, 3).join(' ')} failed:\n${done.stdout}${done.stderr}`
		);
	return done.stdout;
}

/**
 * Writes JSON with the repository's indentation.
 * @param {string} rel Repository-relative file.
 * @param {object} value The value.
 * @returns {void}
 */
function writeJson(rel, value) {
	fs.mkdirSync(path.dirname(path.join(ROOT, rel)), { recursive: true });
	fs.writeFileSync(path.join(ROOT, rel), `${JSON.stringify(value, null, '\t')}\n`);
}

/**
 * Applies or prints a prepared move.
 * @param {string[]} argv Command-line arguments.
 * @returns {void}
 */
function main(argv) {
	const folders = argv.filter((arg) => !arg.startsWith('--'));
	const unknown = argv.filter((arg) => arg.startsWith('--') && arg !== '--apply');
	if (folders.length !== 1 || unknown.length)
		throw new Error('usage: move-to-package.cjs <prepared folder> [--apply]');
	const prepared = path.resolve(folders[0]);
	const move = readMove(prepared);
	const manifest = structuredClone(repoPaths.manifest);
	if (repoPaths.resolveIds(manifest)[move.id])
		throw new Error(`"${move.id}" is a path id already.`);
	const dir = repoPaths.expand(move.dir);
	if (fs.existsSync(path.join(ROOT, dir))) throw new Error(`${dir} already exists.`);
	const moves = move.moves.map((rule) => ({ ...rule, from: repoPaths.expand(rule.from) }));
	const mounted = mountList().map((mount) => mount.to);
	for (const { from } of moves)
		if (mounted.some((to) => from === to || from.startsWith(`${to}/`) || to.startsWith(`${from}/`)))
			throw new Error(`${from} is a module mount already.`);
	const tracked = gitPaths(ROOT, ['ls-files', '-z']);
	const files = assignFiles(moves, dir, tracked);
	const dirty = run('git', ['status', '--porcelain', '--', ...new Set(moves.map((m) => m.from))]);
	if (dirty.trim()) throw new Error(`commit or discard these changes first:\n${dirty}`);

	console.log(`${files.length} files into ${dir}:`);
	for (const { from, to } of moves)
		console.log(
			`  ${from} -> ${to} (${files.filter((f) => f.from === from || f.from.startsWith(`${from}/`)).length} under it)`
		);
	if (!argv.includes('--apply')) return console.log('Dry run (add --apply to act).');

	const written = new Set();
	for (const { from, to } of files) {
		fs.mkdirSync(path.dirname(path.join(ROOT, to)), { recursive: true });
		fs.renameSync(path.join(ROOT, from), path.join(ROOT, to));
		written.add(from).add(to);
	}

	manifest.anchors[move.id] = move.dir;
	manifest.mounts.push(...mountsOf(move.moves, move.id));
	writeJson(repoPaths.MANIFEST_REL, manifest);
	written.add(repoPaths.MANIFEST_REL);

	const name = path.posix.basename(dir);
	const { description, entry, test, platforms, where } = move.module;
	writeJson(`${dir}/${modules.MODULE_FILE}`, {
		schema: 1,
		name,
		kind: 'package',
		description,
		entry,
		test,
		platforms,
		where
	});
	writeJson(`${dir}/package.json`, {
		name: `${modules.NPM_SCOPE}/${name}`,
		version: '0.0.0',
		private: true,
		description,
		license: 'MIT',
		main: entry
	});
	fs.writeFileSync(path.join(ROOT, dir, README_FILE), move.readme);
	fs.writeFileSync(
		path.join(ROOT, dir, 'CHANGELOG.md'),
		`<!-- ${dir}/CHANGELOG.md -->\n\n# ${modules.NPM_SCOPE}/${name}\n\n## Unreleased\n\n- ${move.changelog}\n`
	);
	for (const file of [modules.MODULE_FILE, 'package.json', README_FILE, 'CHANGELOG.md'])
		written.add(`${dir}/${file}`);

	for (const file of OPTIONAL_FILES) {
		if (!fs.existsSync(path.join(prepared, file))) continue;
		fs.copyFileSync(path.join(prepared, file), path.join(ROOT, dir, file));
		written.add(`${dir}/${file}`);
	}

	const byFile = new Map(files.map(({ from, to }) => [from, to]));
	const lint = repoPaths.rel('tools.lint');
	for (const file of tracked.filter((f) => f.startsWith(`${lint}/`) && f.endsWith('.json'))) {
		const next = rekey(JSON.parse(fs.readFileSync(path.join(ROOT, file), 'utf8')), byFile);
		if (!next) continue;
		writeJson(file, next);
		written.add(file);
	}

	const whole = moves
		.filter((rule) => moves.filter((other) => other.from === rule.from).length === 1)
		.map(({ from, to }) => ({ from, to: `${dir}/${to}` }));
	const appDir = path.posix.dirname(repoPaths.rel('ergoptia.shared'));
	// History, plans and changelogs tell the past; the skill mirror follows its source.
	const kept = [...manifest.history, '{docs.plans}/**', '**/CHANGELOG.md', '.claude/**'].map(
		(glob) => globToRegExp(repoPaths.expand(glob))
	);
	for (const file of tracked) {
		if (!file.endsWith('.md') || byFile.has(file) || kept.some((re) => re.test(file))) continue;
		const text = fs.readFileSync(path.join(ROOT, file), 'utf8');
		const next = rewriteProse(text, files, whole, appDir);
		if (next === text) continue;
		fs.writeFileSync(path.join(ROOT, file), next);
		written.add(file);
	}

	const prettier = require.resolve('prettier/bin/prettier.cjs');
	// Never the moved files: they stay byte-identical.
	const moved = new Set(files.flatMap(({ from, to }) => [from, to]));
	const formatted = [...written].filter((file) => /\.(json|md)$/.test(file) && !moved.has(file));
	run(process.execPath, [prettier, '--write', '--log-level', 'warn', ...formatted]);
	run('npm', ['install', '--package-lock-only', '--ignore-scripts', '--no-audit', '--no-fund']);
	written.add('package-lock.json');
	run(process.execPath, [repoPaths.abs('tools.build', 'gen-all.cjs')]);
	run('npm', ['run', '-s', 'sync:agent-skills']);
	const outputs = JSON.parse(
		run(process.execPath, [
			'-e',
			'process.stdout.write(JSON.stringify(require(process.argv[1]).allOutputs()))',
			repoPaths.abs('tools.build', 'generators.cjs')
		])
	);
	fs.rmSync(prepared, { recursive: true });
	const preparedRel = path.relative(ROOT, prepared).split(path.sep).join('/');
	if (tracked.some((file) => file.startsWith(`${preparedRel}/`))) written.add(preparedRel);
	run('git', ['add', '-A', '--', ...written, ...outputs, '.claude/skills']);
	console.log('Staged the move; run the gates, then commit it as one commit.');
}

if (require.main === module) {
	try {
		main(process.argv.slice(2));
	} catch (error) {
		console.error(`move-to-package: ${error.message}`);
		process.exitCode = 1;
	}
}

module.exports = { assignFiles, mountsOf, rewriteProse, rekey };
