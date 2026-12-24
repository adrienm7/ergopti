// tools/maintainer/move-to-package.cjs

/**
 * ==============================================================================
 * MODULE: Package Move
 * DESCRIPTION:
 * Moves a feature of the app tree into its package and leaves
 * a module mount at each old folder (restructure plan section 9.12), from a
 * prepared folder that holds the move as data:
 *   move.json   the path id and the folders to move; for a new package also its
 *               folder and the module.json fields it declares;
 *   README.md   a new package's README;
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
 * folder or a file of the app tree, `to` its place inside the package, whose
 * code folder is written {src}; `only`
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
const IGNORE_FILE = '.prettierignore';
const README_FILE = 'README.md';
/** The package's code folder, written {src} in move.json. */
const CODE_DIR = 'src';
/** Counted where the application holds the file, its mount, so a move leaves it alone. */
const MOUNT_BASELINE = 'hex-literal-baseline.json';
/** Prepared files copied to the package root when present. */
const OPTIONAL_FILES = Object.freeze(['README.fr.md', 'competitors.json', 'competitors.fr.json']);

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
 * Adds the new mounts to the mount block of .prettierignore: a copy is
 * formatted at its package source, and reformatting it would make it drift.
 * @param {string} text The ignore file.
 * @param {string[]} mounts The mounted folders, each ending with « / », and files.
 * @param {string} appDir The app folder, left out of an entry.
 * @returns {string} The new text.
 * @throws {Error} When the file lost its mount block.
 */
function ignoreMounts(text, mounts, appDir) {
	const lines = text.split('\n');
	const start = lines.findIndex((line) => line.startsWith('# Package mounts'));
	if (start === -1) throw new Error('.prettierignore: no « # Package mounts » block.');
	let end = start;
	while (lines[end]?.startsWith('#')) end++;
	while (lines[end]?.startsWith('**/')) end++;
	const entries = mounts.map((mount) => `**/${mount.slice(appDir.length + 1)}`);
	lines.splice(end, 0, ...entries.filter((entry) => !lines.includes(entry)));
	return lines.join('\n');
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
 * Gives moved files their counts in a ratchet baseline: every table keyed by
 * path, at any depth, since a baseline may hold one table per rule.
 * @param {object} body A baseline.
 * @param {Map<string, string>} moved Old path to new path.
 * @returns {object | null} The new baseline, or null when no key moved.
 */
function rekey(body, moved) {
	let changed = false;
	const visit = (value) => {
		if (value === null || typeof value !== 'object' || Array.isArray(value)) return value;
		const keys = Object.keys(value);
		const entries = keys.map((key) => [moved.get(key) ?? key, visit(value[key])]);
		if (!keys.some((key) => moved.has(key))) return Object.fromEntries(entries);
		changed = true;
		const sorted = keys.every((key, index) => !index || keys[index - 1] < key);
		if (sorted) entries.sort(([a], [b]) => (a < b ? -1 : 1));
		return Object.fromEntries(entries);
	};
	const next = visit(body);
	return changed ? next : null;
}

/**
 * Refuses a tracked file that Git ignores: a mount skips what Git ignores, so
 * the application would lose it without a word.
 * @param {string[]} ignored The tracked files an ignore rule matches.
 * @param {{from: string}[]} files The planned file moves.
 * @returns {void}
 * @throws {Error} When a moved file is ignored.
 */
function refuseIgnored(ignored, files) {
	const lost = files.map(({ from }) => from).filter((file) => ignored.includes(file));
	if (lost.length)
		throw new Error(`tracked but ignored, so no mount would hold it: ${lost.join(', ')}.`);
}

/**
 * Reads and checks a prepared move.
 * @param {string} folder The prepared folder.
 * @returns {object} The parsed move, its expanded rules and package folder.
 */
function readMove(folder) {
	const text = fs.readFileSync(path.join(folder, MOVE_FILE), 'utf8');
	const move = JSON.parse(text.replaceAll('{src}', CODE_DIR));
	for (const key of ['id', 'moves'])
		if (!move[key]) throw new Error(`${MOVE_FILE}: missing "${key}".`);
	const known = repoPaths.resolveIds(repoPaths.manifest)[move.id];
	if (Boolean(move.module) !== Boolean(move.dir))
		throw new Error(`${MOVE_FILE}: "dir" and "module" describe a new package together.`);
	if (move.module && known) throw new Error(`"${move.id}" is a path id already.`);
	if (!move.module && !known)
		throw new Error(`"${move.id}" is no path id: give "dir" and "module".`);
	const dir = known ?? repoPaths.expand(move.dir);
	const rules = move.moves.map((rule) => ({ ...rule, from: repoPaths.expand(rule.from) }));
	return { ...move, dirTemplate: move.dir, dir, rules };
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
 * Refuses a move the tree is not ready for, before anything is written.
 * @param {{dir: string, module?: object, rules: {from: string}[]}} move The move.
 * @param {{to: string}[]} files The planned file moves.
 * @returns {void}
 */
function checkReady(move, files) {
	if (move.module && fs.existsSync(path.join(ROOT, move.dir)))
		throw new Error(`${move.dir} already exists.`);
	const inside = (a, b) => a === b || a.startsWith(`${b}/`);
	for (const { from } of move.rules)
		if (mountList().some(({ to }) => inside(from, to) || inside(to, from)))
			throw new Error(`${from} is a module mount already.`);
	for (const { to } of files)
		if (fs.existsSync(path.join(ROOT, to))) throw new Error(`${to} already exists.`);
	const sources = new Set(move.rules.map((rule) => rule.from));
	const dirty = run('git', ['status', '--porcelain', '--', ...sources]);
	if (dirty.trim()) throw new Error(`commit or discard these changes first:\n${dirty}`);
}

/**
 * Writes the files a new package has besides the moved ones.
 * @param {object} move The move.
 * @param {string} prepared The prepared folder.
 * @returns {string[]} The files written.
 */
function writeModuleFiles({ dir, module, changelog }, prepared) {
	const name = path.posix.basename(dir);
	const npmName = `${modules.NPM_SCOPE}/${name}`;
	const { description, entry, test, platforms, where } = module;
	const identity = { schema: 1, name, kind: 'package', description, entry, test };
	writeJson(`${dir}/${modules.MODULE_FILE}`, { ...identity, platforms, where });
	writeJson(`${dir}/package.json`, {
		name: npmName,
		version: '0.0.0',
		private: true,
		description,
		license: 'MIT',
		main: entry
	});
	fs.writeFileSync(
		path.join(ROOT, dir, 'CHANGELOG.md'),
		`<!-- ${dir}/CHANGELOG.md -->\n\n# ${npmName}\n\n## Unreleased\n\n- ${changelog}\n`
	);
	const copied = [README_FILE, ...OPTIONAL_FILES].filter(
		(file) => file === README_FILE || fs.existsSync(path.join(prepared, file))
	);
	for (const file of copied) fs.copyFileSync(path.join(prepared, file), path.join(ROOT, dir, file));
	return [modules.MODULE_FILE, 'package.json', 'CHANGELOG.md', ...copied].map((f) => `${dir}/${f}`);
}

/**
 * Carries the ratchet counts and the prose of the moved files.
 * @param {object} move The move.
 * @param {{from: string, to: string}[]} files The file moves.
 * @param {string[]} tracked Every tracked file before the move.
 * @returns {string[]} The files rewritten.
 */
function followReferences(move, files, tracked) {
	const written = [IGNORE_FILE];
	const appDir = path.posix.dirname(repoPaths.rel('ergoptia.shared'));
	const ignored = fs.readFileSync(path.join(ROOT, IGNORE_FILE), 'utf8');
	// A macOS application is a folder whose name has an extension: ask the files.
	const folder = (mount) => files.some(({ from }) => from.startsWith(`${mount}/`));
	const mounts = [...new Set(move.rules.map((rule) => rule.from))].map((mount) =>
		folder(mount) ? `${mount}/` : mount
	);
	fs.writeFileSync(path.join(ROOT, IGNORE_FILE), ignoreMounts(ignored, mounts, appDir));
	const byFile = new Map(files.map(({ from, to }) => [from, to]));
	const lint = repoPaths.rel('tools.lint');
	const counted = (f) =>
		f.startsWith(`${lint}/`) && f.endsWith('.json') && f !== `${lint}/${MOUNT_BASELINE}`;
	for (const file of tracked.filter(counted)) {
		const next = rekey(JSON.parse(fs.readFileSync(path.join(ROOT, file), 'utf8')), byFile);
		if (!next) continue;
		writeJson(file, next);
		written.push(file);
	}
	const whole = move.rules
		.filter((rule) => move.rules.filter((other) => other.from === rule.from).length === 1)
		.map(({ from, to }) => ({ from, to: `${move.dir}/${to}` }));
	const { history } = repoPaths.manifest;
	// History, plans and changelogs tell the past; the skill mirror follows its source.
	const kept = [...history, '{docs.plans}/**', '**/CHANGELOG.md', '.claude/**'].map((glob) =>
		globToRegExp(repoPaths.expand(glob))
	);
	for (const file of tracked) {
		if (!file.endsWith('.md') || byFile.has(file) || kept.some((re) => re.test(file))) continue;
		const text = fs.readFileSync(path.join(ROOT, file), 'utf8');
		const next = rewriteProse(text, files, whole, appDir);
		if (next === text) continue;
		fs.writeFileSync(path.join(ROOT, file), next);
		written.push(file);
	}
	return written;
}

/**
 * Regenerates every projection of the moved tree.
 * @returns {string[]} The generated paths and the lockfile.
 */
function regenerate() {
	run('npm', ['install', '--package-lock-only', '--ignore-scripts', '--no-audit', '--no-fund']);
	run(process.execPath, [repoPaths.abs('tools.build', 'gen-all.cjs')]);
	run('npm', ['run', '-s', 'sync:agent-skills']);
	const list = 'process.stdout.write(JSON.stringify(require(process.argv[1]).allOutputs()))';
	const registry = repoPaths.abs('tools.build', 'generators.cjs');
	const outputs = JSON.parse(run(process.execPath, ['-e', list, registry]));
	return [...outputs, 'package-lock.json', '.claude/skills'];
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
	const tracked = gitPaths(ROOT, ['ls-files', '-z']);
	const files = assignFiles(move.rules, move.dir, tracked);
	checkReady(move, files);
	refuseIgnored(gitPaths(ROOT, ['ls-files', '-z', '-i', '-c', '--exclude-standard']), files);
	console.log(`${files.length} files into ${move.dir}:`);
	for (const { from, to } of move.rules) console.log(`  ${from} -> ${to}`);
	if (!argv.includes('--apply')) return console.log('Dry run (add --apply to act).');

	for (const { from, to } of files) {
		fs.mkdirSync(path.dirname(path.join(ROOT, to)), { recursive: true });
		fs.renameSync(path.join(ROOT, from), path.join(ROOT, to));
	}
	const manifest = structuredClone(repoPaths.manifest);
	if (move.module) manifest.anchors[move.id] = move.dirTemplate;
	manifest.mounts.push(...mountsOf(move.moves, move.id));
	writeJson(repoPaths.MANIFEST_REL, manifest);
	// Never the moved files: they stay byte-identical, so only these are formatted.
	const written = [
		repoPaths.MANIFEST_REL,
		...(move.module ? writeModuleFiles(move, prepared) : []),
		...followReferences(move, files, tracked)
	];
	const prettier = require.resolve('prettier/bin/prettier.cjs');
	run(process.execPath, [
		prettier,
		'--write',
		'--log-level',
		'warn',
		...written.filter((file) => /\.(json|md)$/.test(file))
	]);
	const outputs = regenerate();
	const preparedRel = path.relative(ROOT, prepared).split(path.sep).join('/');
	fs.rmSync(prepared, { recursive: true });
	if (tracked.some((file) => file.startsWith(`${preparedRel}/`))) written.push(preparedRel);
	const moved = files.flatMap(({ from, to }) => [from, to]);
	run('git', ['add', '-A', '--', ...new Set([...moved, ...written, ...outputs])]);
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

module.exports = {
	readMove,
	assignFiles,
	mountsOf,
	ignoreMounts,
	rewriteProse,
	rekey,
	refuseIgnored
};
