// tools/maintainer/replay-moves.cjs

/**
 * ==============================================================================
 * MODULE: Move Replay
 * DESCRIPTION:
 * Replays the moves of moves/groups.json, beside it, on the checkout: each
 * group is one command and one commit. The move itself is made by split-folder.cjs
 * or move-to-package.cjs from the group's data; this tool then applies the listed
 * replacements and formats. The hash pins, the French prints, the generators and
 * the ratchets are settled once, after the last group: run for each group, they took
 * nine tenths of a replay. A branch that holds an old result never merges it: it replays.
 *
 * USAGE:
 *   npm run replay:moves -- --list
 *   npm run replay:moves -- --group <id> [--group <id>...] [--apply] [--commit]
 *   npm run replay:moves -- --late <commit before the merge> [--apply] [--commit]
 *   --late    after a merge: move the files the other branch added at the places the
 *             landed groups left, and rewrite the old names in the files it changed. A
 *             file no row places stops it
 *   --apply   act on a clean tree and stage the result (dry run without it)
 *   --no-gen  leave the generators out, to read a rehearsal sooner
 *   --commit  with --apply, commit each group with its message, every hook on. Several
 *             groups are settled in a commit of their own; what the checks read is
 *             recorded in the last one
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
/** The npm scripts of the ratchets a move lowers: names, styles and code. */
const RATCHETS = Object.freeze([
	'test:product-name-literals',
	'test:css-quality-ratchet',
	'test:code-quality-ratchet',
	'test:adapter-only-folders'
]);

/** Writes the copies of the package files the applications read. */
const MOUNTS_PROGRAM = 'build-module-mounts.cjs';
/** The npm script that records what each check reads. */
const RECORDER = 'record:check-scans';
/** The commits that follow the groups. */
const SETTLED = 'chore(tools): settle the pins, tables and counts after the moves';
const RECORDED = 'chore(tools): record what the checks read at the new places';
const LATE = 'refactor(tools): move what came at the old places after the moves';

/**
 * Parses the command line.
 * @param {string[]} argv
 * @returns {{list: boolean, groups: string[], late: string|null, apply: boolean, commit: boolean, gen: boolean}}
 */
function parseArgs(argv) {
	const opts = { list: false, groups: [], late: null, apply: false, commit: false, gen: true };
	for (let i = 0; i < argv.length; i++) {
		if (argv[i] === '--list') opts.list = true;
		else if (argv[i] === '--apply') opts.apply = true;
		else if (argv[i] === '--late' && argv[i + 1]) opts.late = argv[++i];
		else if (argv[i] === '--commit') opts.commit = true;
		else if (argv[i] === '--no-gen') opts.gen = false;
		else if (argv[i] === '--group' && argv[i + 1]) opts.groups.push(argv[++i]);
		else throw new Error(`Unknown argument ${argv[i]}.`);
	}
	if (opts.commit && !opts.apply) throw new Error('--commit needs --apply.');
	if ([opts.list, opts.late !== null, opts.groups.length > 0].filter(Boolean).length !== 1)
		throw new Error('Give either --list, --group or --late.');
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
 * A split group: moves its files and follows their references.
 * @param {object} group
 * @param {string[]} apply `--apply`, or nothing for a dry run.
 * @param {string|null} [since] The commit whose files stay as they are, as split-folder reads it.
 * @returns {[string, string][]} Former and new path of each file.
 * @throws {Error} When a file of a tool folder the group sorts has no row.
 */
function split(group, apply, since = null) {
	const map = path.join(MOVES, group.map);
	const rows = parseMap(fs.readFileSync(map, 'utf8'));
	const tracked = gitPaths(ROOT, ['ls-files', '-z']);
	const sorted = ROOTS.filter((root) => rows.some(({ from }) => path.posix.dirname(from) === root));
	const homeless = homelessFiles(tracked, rows, sorted);
	if (homeless.length)
		throw new Error(`No row of ${group.map} places:\n  ${homeless.join('\n  ')}`);
	const { places } = planSplit(rows, tracked);
	const only = since ? ['--since', since] : [];
	const lists = ['--map', map, '--helpers', HELPERS];
	node(path.join(__dirname, 'split-folder.cjs'), ...lists, ...only, ...apply);
	return [...places];
}

/**
 * A package group: moves its files behind mounts, which its readers go on reading.
 * @param {object} group
 * @param {string[]} apply `--apply`, or nothing for a dry run.
 * @returns {[string, string][]} Former and new path of each file.
 */
function toPackage(group, apply) {
	const command = [path.join(__dirname, 'move-to-package.cjs'), path.join(MOVES, group.folder)];
	if (!apply.length) {
		node(...command);
		return [];
	}
	return inFolder((folder) => {
		const moves = path.join(folder, 'moves.json');
		node(...command, ...apply, `--moves=${moves}`);
		return JSON.parse(fs.readFileSync(moves, 'utf8'));
	});
}

/** Runs a body with a folder of its own. */
function inFolder(body) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'replay-moves-'));
	try {
		return body(folder);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

const KINDS = Object.freeze({ split, package: toPackage });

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
 * Replays one group: its moves, their references and the listed edits.
 * @param {object} group
 * @param {Object<string, string>} names As editsOf reads them.
 * @param {string|null} late For a group that landed: the commit before the merge to follow.
 * @returns {[string, string][]} Former and new path of each file.
 */
function replay(group, names, late) {
	const moves = KINDS[group.kind](group, ['--apply'], late);
	stageAll();
	node(repoPaths.abs('tools.lint', 'lint-conventions.js'), '--fix-banners');
	stageAll();
	respell();
	const edits = editsOf(group, names);
	if (edits.length) {
		// The listed edits were read on formatted text, so they fit only that.
		formatStaged();
		const since = ['diff', '--name-only', '--diff-filter=d', '-z', late];
		applyEdits(ROOT, edits, gitPaths(ROOT, late ? since : ['ls-files', '-z']), late !== null);
	}
	// The spelling or an edit may have changed a file a mount copies.
	node(mountsProgram());
	stageAll();
	return moves;
}

/** Formats what is staged. */
const formatStaged = () => node(repoPaths.abs('tools.lint', 'format.cjs'), '--staged');

/**
 * Where a file stands after every move. A file a mount still serves keeps its place.
 * @param {Map<string, string>[]} steps The moves of each group, in order.
 * @returns {(rel: string) => string}
 */
function followed(steps) {
	return (rel) =>
		steps.reduce((at, places) => {
			const to = places.get(at);
			return to && !fs.existsSync(path.join(ROOT, at)) ? to : at;
		}, rel);
}

/**
 * Carries what the moves changed besides the paths, once for all the groups.
 * @param {object} start What the tree held before the first group.
 * @param {(rel: string) => string} target Where a file stands now.
 * @param {boolean} gen Whether the generators run.
 */
function settle({ before, derived }, target, gen) {
	formatStaged();
	node(repoPaths.abs('tools', 'agents/sync-skills.cjs'), 'write');
	restampTranslations(ROOT, before, target);
	const copy = () => node(repoPaths.abs('tools', 'build/mounts/build-module-mounts.cjs'));
	console.log(`Hash pins resealed: ${resealCopied(ROOT, before, target, copy)}`);
	stageAll();
	carryDerivedPins(ROOT, derived, derivedPins(), target);
	console.log(`After the derived pins: ${resealPins(ROOT, before, target)}`);
	if (gen) {
		node(programOf('gen'));
		console.log(`After the generators: ${resealPins(ROOT, before, target)}`);
	}
	lowerRatchets();
	stageAll();
}

/** Commits what is staged, when something is. */
function commit(message) {
	if (git('diff', '--cached', '--name-only').trim()) run('git', ['commit', '-q', '-m', message]);
}

/** The message of the commit that settles a replay. */
const messageOf = (groups, late) => (late ? LATE : groups.length > 1 ? SETTLED : groups[0].message);

/**
 * Replays groups on a clean tree.
 * @param {object[]} groups In the order they land.
 * @param {{commit: boolean, gen: boolean, late: string|null}} opts
 * @param {{names: Object<string, string>, observed: string[]}} list What else the list
 *   says: the names as editsOf reads them, and the checks to observe in any case.
 */
function replayAll(groups, opts, { names, observed }) {
	const dirty = git('status', '--porcelain', '--untracked-files=no');
	if (dirty.trim()) throw new Error(`Commit or discard these changes first:\n${dirty}`);
	const { projections } = JSON.parse(fs.readFileSync(PROJECTIONS, 'utf8'), (key, value) =>
		key === 'under' ? repoPaths.expand(value) : value
	);
	inFolder((folder) => {
		const [current, carried] = ['current', 'carried'].map((name) => path.join(folder, name));
		const isRecorded = opts.commit && opts.gen;
		if (isRecorded) node(programOf(RECORDER), `--current=${current}`);
		const start = {
			commit: git('rev-parse', 'HEAD').trim(),
			before: snapshot(ROOT, gitPaths(ROOT, ['ls-files', '-z']), projections),
			derived: derivedPins()
		};
		const steps = [];
		const target = followed(steps);
		for (const group of groups) {
			steps.push(new Map(replay(group, names, opts.late)));
			// One group alone is settled in its own commit.
			if (groups.length > 1 && opts.commit && !opts.late) commit(group.message);
		}
		settle(start, target, opts.gen);
		if (opts.commit) commit(messageOf(groups, opts.late));
		if (!isRecorded) return;
		const ids = JSON.parse(fs.readFileSync(current, 'utf8'));
		const moves = steps.flatMap((places) => [...places]);
		fs.writeFileSync(carried, JSON.stringify({ ids, moves }));
		node(programOf(RECORDER), `--carried=${carried}`, `--moved-since=${start.commit}`, ...observed);
		stageAll();
		commit(RECORDED);
	});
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
	inFolder((folder) => {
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
	});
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

/** The program that writes the module mounts, wherever a split put it. */
function mountsProgram() {
	const [found] = gitPaths(ROOT, ['ls-files', '-z', '--', `:(glob)**/${MOUNTS_PROGRAM}`]);
	if (!found) throw new Error(`${MOUNTS_PROGRAM} is not in the repository.`);
	return path.join(ROOT, found);
}

/** Commits with the move the counts it lowered, and stops on one it raised. */
function lowerRatchets() {
	stageAll();
	for (const name of RATCHETS) node(programOf(name), '--shrink');
	stageAll();
	formatStaged();
}

/**
 * Replays the groups asked for, in the order of the list.
 */
function main() {
	const opts = parseArgs(process.argv.slice(2));
	const { groups, ...list } = JSON.parse(fs.readFileSync(path.join(MOVES, 'groups.json'), 'utf8'));
	if (opts.list) {
		for (const { id, kind, message } of groups) console.log(`${id} (${kind}): ${message}`);
		return;
	}
	const unknown = opts.groups.filter((id) => !groups.some((group) => group.id === id));
	if (unknown.length) throw new Error(`Unknown group: ${unknown.join(', ')}.`);
	const wanted = groups.filter(({ id, kind, landed }) =>
		opts.late ? landed && kind === 'split' : opts.groups.includes(id)
	);
	if (opts.apply) replayAll(wanted, opts, list);
	else for (const group of wanted) KINDS[group.kind](group, [], opts.late);
}

try {
	main();
} catch (error) {
	console.error(`replay-moves: ${error.message}`);
	process.exitCode = 1;
}
