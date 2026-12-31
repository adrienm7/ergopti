// tools/maintainer/replay-moves.cjs

/**
 * ==============================================================================
 * MODULE: Move Replay
 * DESCRIPTION:
 * Replays the moves of moves/groups.json, beside it, on the checkout: each
 * group is one command and one commit. The move itself is made by split-folder.cjs
 * or move-to-package.cjs from the group's data; this tool then applies the listed
 * replacements, carries the hash pins and the French prints, regenerates, formats
 * and stages. A branch that holds an old result never merges it: it replays.
 *
 * USAGE:
 *   npm run replay:moves -- --list
 *   npm run replay:moves -- --group <id> [--group <id>...] [--apply] [--commit]
 *   --apply   act on a clean tree and stage the result (dry run without it)
 *   --no-gen  leave the generators out, to read a rehearsal sooner
 *   --commit  with --apply, commit each group with its message, every hook on
 * replay-moves.md, in the tooling documentation, documents it.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { parseMap, planSplit } = require('../lib/modules/path-moves.cjs');
const { ROOTS, homelessFiles } = require('../lib/modules/tool-roots.cjs');
const {
	applyEdits,
	carryDerivedPins,
	followQuotes,
	quotedLines,
	resealCopied,
	resealPins,
	respelledLines,
	restampTranslations,
	snapshot
} = require('../lib/modules/move-fixups.cjs');

const ROOT = repoPaths.REPO_ROOT;
const MOVES = path.join(__dirname, 'moves');
const HELPERS = path.join(MOVES, 'helpers.json');
const PROJECTIONS = path.join(MOVES, 'projections.json');
/** The npm scripts of the ratchets a move lowers: paths, names, styles and code. */
const RATCHETS = Object.freeze([
	'test:repo-path-literals',
	'test:product-name-literals',
	'test:css-quality-ratchet',
	'test:code-quality-ratchet',
	'test:adapter-only-folders'
]);

/**
 * Parses the command line.
 * @param {string[]} argv
 * @returns {{list: boolean, groups: string[], apply: boolean, commit: boolean, gen: boolean}}
 */
function parseArgs(argv) {
	const opts = { list: false, groups: [], apply: false, commit: false, gen: true };
	for (let i = 0; i < argv.length; i++) {
		if (argv[i] === '--list') opts.list = true;
		else if (argv[i] === '--apply') opts.apply = true;
		else if (argv[i] === '--commit') opts.commit = true;
		else if (argv[i] === '--no-gen') opts.gen = false;
		else if (argv[i] === '--group' && argv[i + 1]) opts.groups.push(argv[++i]);
		else throw new Error(`Unknown argument ${argv[i]}.`);
	}
	if (opts.commit && !opts.apply) throw new Error('--commit needs --apply.');
	if (opts.list === opts.groups.length > 0) throw new Error('Give either --list or --group.');
	return opts;
}

/**
 * Runs a program in the checkout and stops on its failure.
 * @param {string} program
 * @param {string[]} args
 * @param {boolean} [isQuiet] Return its output instead of showing it.
 * @returns {string}
 */
function run(program, args, isQuiet = false) {
	const done = spawnSync(program, args, {
		cwd: ROOT,
		encoding: 'utf8',
		maxBuffer: 1 << 28,
		stdio: isQuiet ? 'pipe' : ['ignore', 'inherit', 'inherit'],
		windowsHide: true
	});
	if (done.error) throw done.error;
	if (done.status !== 0)
		throw new Error(
			`${path.basename(program)} ${args.slice(0, 3).join(' ')} failed. ${done.stderr || ''}`
		);
	return done.stdout;
}

const git = (...args) => run('git', args, true);
const node = (...args) => run(process.execPath, args);

/** Stages every change: the tree was clean when the group started. */
const stageAll = () => git('add', '-A', '--', '.');

/**
 * A split group: its command and where each file stands afterward.
 * @param {object} group
 * @returns {{command: string[], target: (rel: string) => string}}
 * @throws {Error} When a file of a tool folder the group sorts has no row.
 */
function splitOf(group) {
	const map = path.join(MOVES, group.map);
	const rows = parseMap(fs.readFileSync(map, 'utf8'));
	const tracked = gitPaths(ROOT, ['ls-files', '-z']);
	const sorted = ROOTS.filter((root) => rows.some(({ from }) => path.posix.dirname(from) === root));
	const homeless = homelessFiles(tracked, rows, sorted);
	if (homeless.length)
		throw new Error(`No row of ${group.map} places:\n  ${homeless.join('\n  ')}`);
	const { places } = planSplit(rows, tracked);
	return {
		command: [path.join(__dirname, 'split-folder.cjs'), '--map', map, '--helpers', HELPERS],
		target: (rel) => places.get(rel) ?? rel
	};
}

/**
 * A package group: its command. Its readers keep the old path, so only the moved
 * files change place, and a mount stands where each was.
 * @param {object} group
 * @returns {{command: string[], target: (rel: string) => string}}
 */
function packageOf(group) {
	return {
		command: [path.join(__dirname, 'move-to-package.cjs'), path.join(MOVES, group.folder)],
		target: (rel) => rel
	};
}

const KINDS = Object.freeze({ split: splitOf, package: packageOf });

/**
 * The replacements of a group, with their paths expanded and the folder names of
 * today: the texts were read before a rename that may land first.
 * @param {object} group
 * @param {Object<string, string>} names Each name the texts hold, to the path id of its folder.
 * @returns {object[]} As applyEdits reads them.
 */
function editsOf(group, names) {
	if (!group.edits) return [];
	const today = (text) =>
		Object.entries(names).reduce(
			(out, [name, id]) => out.replaceAll(name, path.posix.basename(repoPaths.rel(id))),
			text
		);
	const edits = JSON.parse(fs.readFileSync(path.join(MOVES, group.edits), 'utf8'));
	return edits.map((edit) =>
		Object.fromEntries(
			Object.entries(edit).map(([key, value]) => {
				if (typeof value !== 'string') return [key, value];
				return [key, key === 'file' || key === 'files' ? repoPaths.expand(value) : today(value)];
			})
		)
	);
}

/**
 * Replays one group.
 * @param {object} group
 * @param {{apply: boolean, commit: boolean, gen: boolean}} opts
 * @param {Object<string, string>} names As editsOf reads them.
 */
function replay(group, opts, names) {
	const { command, target } = KINDS[group.kind](group);
	if (!opts.apply) {
		node(...command);
		return;
	}
	const dirty = git('status', '--porcelain', '--untracked-files=no');
	if (dirty.trim()) throw new Error(`Commit or discard these changes first:\n${dirty}`);
	const { projections } = JSON.parse(fs.readFileSync(PROJECTIONS, 'utf8'), (key, value) =>
		key === 'under' ? repoPaths.expand(value) : value
	);
	const before = snapshot(ROOT, gitPaths(ROOT, ['ls-files', '-z']), projections);
	const derived = derivedPins();
	node(...command, '--apply');
	stageAll();
	node(repoPaths.abs('tools.lint', 'lint-conventions.js'), '--fix-banners');
	stageAll();
	respell();
	const format = [repoPaths.abs('tools.lint', 'format.cjs'), '--staged'];
	node(...format);
	// The listed edits were read on formatted text, so they fit only that.
	applyEdits(ROOT, editsOf(group, names), gitPaths(ROOT, ['ls-files', '-z']));
	stageAll();
	node(...format);
	node(repoPaths.abs('tools', 'agents/sync-skills.cjs'), 'write');
	restampTranslations(ROOT, before, target);
	const copy = () => node(repoPaths.abs('tools', 'build/mounts/build-module-mounts.cjs'));
	console.log(`Hash pins resealed: ${resealCopied(ROOT, before, target, copy)}`);
	stageAll();
	carryDerivedPins(ROOT, derived, derivedPins(), target);
	console.log(`After the derived pins: ${resealPins(ROOT, before, target)}`);
	if (opts.gen) {
		node(programOf('gen'));
		console.log(`After the generators: ${resealPins(ROOT, before, target)}`);
	}
	lowerRatchets();
	stageAll();
	if (opts.commit) run('git', ['commit', '-q', '-m', group.message]);
}

/**
 * Gives the moved lines the American spelling their gate asks of a new file, and
 * the same spelling to the checks that quote one of those lines.
 */
function respell() {
	const former = git('write-tree').trim();
	node(repoPaths.abs('tools.lint', 'check-american-english.cjs'), '--staged', '--write');
	stageAll();
	const quoted = quotedLines(
		respelledLines(git('diff', '--cached', '-U0', '--no-renames', former))
	);
	if (quoted.size === 0) return;
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'replay-moves-'));
	try {
		const lines = path.join(folder, 'lines');
		fs.writeFileSync(lines, [...quoted.keys()].join('\n'));
		const found = spawnSync('git', ['grep', '-lzFf', lines, '--', repoPaths.rel('tools')], {
			cwd: ROOT,
			encoding: 'utf8',
			maxBuffer: 1 << 28
		});
		// git grep ends with 1 when no file quotes a line.
		if (found.status > 1) throw new Error(`git grep failed. ${found.stderr}`);
		followQuotes(ROOT, found.stdout.split('\0').filter(Boolean), quoted);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
	stageAll();
}

/**
 * The pins computed from several files, such as the fingerprint of the sources of
 * the Windows navigation DLL, read by the tools of the tree as it stands: in a
 * process of its own, since a step also moves those tools.
 * @returns {Object<string, string>} Each file that holds one, to its value.
 */
function derivedPins() {
	const repin = repoPaths.abs('tools', 'audit/structure/repin.cjs');
	const script = `process.stdout.write(JSON.stringify(require(process.argv[1]).deriveAll({})))`;
	return JSON.parse(run(process.execPath, ['-e', script, repin], true));
}

/**
 * The program an npm script runs, wherever a split put it.
 * @param {string} name The script.
 * @returns {string} Its absolute path.
 */
function programOf(name) {
	const { scripts } = JSON.parse(fs.readFileSync(path.join(ROOT, 'package.json'), 'utf8'));
	const [, script] = /node (\S+)/.exec(scripts[name]);
	return path.join(ROOT, script);
}

/** Commits with the move the counts it lowered, and stops on one it raised. */
function lowerRatchets() {
	stageAll();
	for (const name of RATCHETS) node(programOf(name), '--shrink');
	stageAll();
	node(repoPaths.abs('tools.lint', 'format.cjs'), '--staged');
}

/**
 * Replays the groups asked for, in the order of the list.
 */
function main() {
	const opts = parseArgs(process.argv.slice(2));
	const { groups, names } = JSON.parse(fs.readFileSync(path.join(MOVES, 'groups.json'), 'utf8'));
	if (opts.list) {
		for (const { id, kind, message } of groups) console.log(`${id} (${kind}): ${message}`);
		return;
	}
	const unknown = opts.groups.filter((id) => !groups.some((group) => group.id === id));
	if (unknown.length) throw new Error(`Unknown group: ${unknown.join(', ')}.`);
	for (const group of groups.filter(({ id }) => opts.groups.includes(id)))
		replay(group, opts, names);
}

try {
	main();
} catch (error) {
	console.error(`replay-moves: ${error.message}`);
	process.exitCode = 1;
}
