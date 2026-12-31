// tools/maintainer/split-folder.cjs

/**
 * ==============================================================================
 * MODULE: Folder Splitter
 * DESCRIPTION:
 * Splits crowded folders into named subfolders from a move map, file by file:
 * `git mv` of each file, then every reference to a moved file rewritten, in
 * every spelling the repository uses. move-folder.cjs moves a whole folder that
 * has an id in manifest/paths.json; here the folder keeps its id and its place,
 * and only its content is sorted. Dry run by default.
 *
 * USAGE:
 *   npm run split:folder -- --map <file.tsv> [--apply] [--touched <file>]
 *   npm run split:folder -- --range <base>..<tip> [--apply] [--touched <file>]
 *   --map      rows of `old path<TAB>new path`. An old path may hold one `*` in
 *              its last segment; the new side is then a folder ending in `/`.
 *              An exact row wins over a `*` row, and the first `*` row wins.
 *   --range    takes the map from Git's renames in a range already merged here. A
 *              file the range does not know follows its neighbors; when they went to
 *              several folders it stays and is listed.
 *   --helpers  a JSON list of the test helpers that take a tool of a split folder by its
 *              bare name: { files: a glob, call: their names as a pattern, folder }.
 *              Without `call`, the files list such tools, each a whole text in quotes.
 *   --since    a commit: rewrites only the files that differ from it, which are those a
 *              merge brought to a tree that had moved.
 *   --touched  writes the rewritten paths, one per line, for an exact `git add`.
 *
 * FEATURES & RATIONALE:
 * 1. Runs again: a branch started before the split still adds files at the old
 *    places and still names them there. The same command with the same map, after
 *    the merge, moves the late files (the `*` rows place the unknown ones) and
 *    rewrites only what still says the old path, a ../ chain merged into a moved
 *    file included.
 * 2. Two commits: only the pure renames are staged. The rewrites stay in the
 *    working tree, so Git follows each rename at 100 % and a merge does too.
 * 3. Follows depth: a moved file also gets its own ../ chains, its
 *    path.join hops from __dirname and its Python parents[n] re-pointed.
 * 4. Reports the rest: a bare file name in code may be a reference a script
 *    builds at run time. Those lines are printed for a person to read.
 * Its page is split-folder.md, in the tooling documentation.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const { globToRegExp, readText } = require('../lib/quality/literal-ratchet.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { parseMap, planSplit, rowsOfRange } = require('../lib/modules/path-moves.cjs');
const {
	bareMentions,
	emptied,
	rewriteFile,
	rootedPatterns
} = require('../lib/modules/path-rewrites.cjs');
const { followNames, folderVariables } = require('../lib/modules/anchored-names.cjs');

const ROOT = repoPaths.REPO_ROOT;
const posix = path.posix;
const CODE = /\.(?:cjs|mjs|js|py|sh|ps1|lua|json|toml|ya?ml)$/;
const CHECK_RECORD = repoPaths.rel('tools', 'data', 'check-scans.json');

function git(args) {
	const out = spawnSync('git', args, { cwd: ROOT, encoding: 'utf8', windowsHide: true });
	if (out.error) throw out.error;
	if (out.status !== 0) throw new Error(`git ${args[0]} failed: ${out.stderr}`);
	return out.stdout;
}

/**
 * Parses the command line.
 * @param {string[]} argv
 * @returns {{map: string|null, range: string|null, apply: boolean, touched: string|null, helpers: string|null, since: string|null}}
 */
function parseArgs(argv) {
	const opts = { map: null, range: null, apply: false, touched: null, helpers: null, since: null };
	for (let i = 0; i < argv.length; i++) {
		if (argv[i] === '--apply') opts.apply = true;
		else if (['--map', '--range', '--touched', '--helpers', '--since'].includes(argv[i])) {
			if (i + 1 >= argv.length) throw new Error(`${argv[i]} needs a value.`);
			opts[argv[i].slice(2)] = argv[++i];
		} else throw new Error(`Unknown argument ${argv[i]}.`);
	}
	if (!opts.map === !opts.range) throw new Error('Give either --map or --range.');
	const ends = opts.range?.split('..');
	if (ends && (ends.length !== 2 || !ends.every((end) => /^[^.\s]\S*$/.test(end))))
		throw new Error('--range is <base>..<tip>.');
	return opts;
}

/**
 * The move map of a range of commits, for the merged tree.
 * @param {string} range <base>..<tip>.
 * @param {string[]} tracked Repository-relative tracked files.
 * @returns {ReturnType<typeof rowsOfRange>}
 */
function readRange(range, tracked) {
	const [base, tip] = range.split('..');
	const fields = gitPaths(ROOT, [
		'diff',
		'-M',
		'--diff-filter=R',
		'--name-status',
		'-z',
		base,
		tip
	]);
	const renames = [];
	while (fields.length) {
		const [, from, to] = fields.splice(0, 3);
		renames.push({ from, to });
	}
	const known = new Set(gitPaths(ROOT, ['ls-tree', '-r', '--name-only', '-z', tip]));
	const present = new Set(tracked);
	// A file the branch deleted has no place to give.
	const kept = renames.filter(({ from, to }) => present.has(from) || present.has(to));
	const late = tracked.filter(
		(file) => !known.has(file) && !kept.some(({ from }) => from === file)
	);
	return rowsOfRange(kept, late, (file) => present.has(file));
}

/**
 * The test helpers that take a tool by its bare name.
 * @param {string|null} file The --helpers file.
 * @returns {{files: RegExp, call?: string, folder: string}[]}
 */
function readHelpers(file) {
	if (!file) return [];
	return JSON.parse(fs.readFileSync(file, 'utf8')).map(({ files, call, folder }) => ({
		files: globToRegExp(repoPaths.expand(files)),
		call,
		folder: repoPaths.expand(folder)
	}));
}

/**
 * The variables each Python file of a crowded folder gives its siblings, where
 * they hold that folder.
 * @param {string[]} tracked
 * @param {string[]} folders
 * @returns {Map<string, Set<string>>}
 */
function exportedVariables(tracked, folders) {
	const out = new Map();
	for (const file of tracked) {
		const folder = posix.dirname(file);
		if (!file.endsWith('.py') || !folders.includes(folder)) continue;
		const text = readText(file) ?? '';
		const own = [
			...text.matchAll(/^(\w+) = Path\(__file__\)(?:\.resolve\(\))?\.parent[ \t]*$/gm)
		].map((match) => match[1]);
		const found = folderVariables(text, folder, { ids: repoPaths.ids, ownVariables: own });
		if (found.size) out.set(file, found);
	}
	return out;
}

/**
 * Tells whether a Python file imports a module that stood beside it.
 * @param {Set<string>} known Every tracked path.
 * @returns {(old: string) => boolean}
 */
function siblingImporters(known) {
	const answers = new Map();
	return (old) => {
		if (!answers.has(old)) {
			const text = readText(old) ?? '';
			const names = [...text.matchAll(/^[ \t]*(?:from|import) (\w+)/gm)].map((match) => match[1]);
			answers.set(
				old,
				names.some((name) => known.has(`${posix.dirname(old)}/${name}.py`))
			);
		}
		return answers.get(old);
	};
}

/** Every tracked file and every folder that holds one. */
function knownPaths(tracked) {
	const known = new Set(tracked);
	for (const file of tracked)
		for (let dir = posix.dirname(file); dir !== '.'; dir = posix.dirname(dir)) known.add(dir);
	return known;
}

/**
 * Rewrites, in memory, every tracked file that names a moved one.
 * @param {string[]} tracked Repository-relative tracked files.
 * @param {{from: string, to: string}[]} moves The files still to move.
 * @param {Map<string, string>} places Old to new.
 * @param {string} mapRel The move map itself, which keeps the old paths.
 * @param {ReturnType<typeof readHelpers>} helpers
 * @returns {{rewrites: {file: string, text: string}[], mentions: {file: string, line: number, text: string}[]}}
 */
function followReferences(tracked, moves, places, mapRel, helpers) {
	const known = knownPaths([...tracked, ...places.values()]);
	const context = {
		places,
		patterns: rootedPatterns(places, repoPaths.ids),
		exists: (p) => known.has(p)
	};
	const folders = emptied(places);
	const names = {
		places,
		folders,
		helpers,
		ids: repoPaths.ids,
		exists: context.exists,
		exported: exportedVariables(tracked, folders),
		importsSiblings: siblingImporters(known)
	};
	const target = new Map(moves.map(({ from, to }) => [from, to]));
	const origin = new Map([...places].map(([from, to]) => [to, from]));
	const history = repoPaths.manifest.history.map((glob) => globToRegExp(repoPaths.expand(glob)));
	const moved = {
		names: new Map([...places.values()].map((file) => [posix.basename(file), posix.dirname(file)])),
		emptied: emptied(places)
	};
	const rewrites = [];
	const mentions = [];
	for (const file of tracked) {
		if (file === mapRel || history.some((re) => re.test(file))) continue;
		const text = readText(file);
		if (text === null) continue;
		const now = target.get(file) || file;
		const late = !target.has(file) && origin.has(file);
		const before = late ? origin.get(file) : file;
		const out = CODE.test(file)
			? followNames(rewriteFile(text, before, now, { ...context, late }), before, now, {
					...names,
					late
				})
			: rewriteFile(text, before, now, { ...context, late });
		if (out !== text) rewrites.push({ file: now, text: out });
		// In the record of the checks' reads a folder already stands for those below it.
		if (file !== CHECK_RECORD && CODE.test(file))
			for (const hit of bareMentions(out, posix.dirname(now), moved))
				mentions.push({ file: now, ...hit });
	}
	return { rewrites, mentions };
}

function main() {
	const opts = parseArgs(process.argv.slice(2));
	const tracked = gitPaths(ROOT, ['ls-files', '-z']);
	const { rows, unplaced } = opts.map
		? { rows: parseMap(fs.readFileSync(opts.map, 'utf8')), unplaced: [] }
		: readRange(opts.range, tracked);
	const { places, moves, gone } = planSplit(rows, tracked);
	const mapRel = opts.map && path.relative(ROOT, path.resolve(opts.map)).replaceAll('\\', '/');

	let { rewrites, mentions } = followReferences(
		tracked,
		moves,
		places,
		mapRel,
		readHelpers(opts.helpers)
	);
	if (opts.since) {
		const differs = new Set(
			gitPaths(ROOT, ['diff', '--name-only', '--no-renames', '-z', opts.since])
		);
		const origin = new Map(moves.map(({ from, to }) => [to, from]));
		rewrites = rewrites.filter(({ file }) => differs.has(origin.get(file) ?? file));
	}
	console.log(opts.apply ? 'Splitting:' : 'Dry run (add --apply to act):');
	console.log(
		`  ${moves.length} files to move, ${places.size - moves.length - gone.length} already in place`
	);
	console.log(`Rows whose file is at neither place: ${gone.length}`);
	for (const file of gone) console.log(`  ${file}`);
	console.log(`  ${rewrites.length} files with references to rewrite`);
	console.log(`Added files with no single place to go: ${unplaced.length}`);
	for (const { file, folders } of unplaced) console.log(`  ${file}: ${folders.join(', ')}`);
	console.log(`Names without their new folder, to read by hand: ${mentions.length}`);
	for (const { file, line, text } of mentions) console.log(`  ${file}:${line}: ${text}`);
	if (!opts.apply) return;

	const dirty = moves.length
		? git(['status', '--porcelain', '--', ...moves.map((m) => m.from)])
		: '';
	if (dirty.trim()) throw new Error(`Commit or discard these changes first:\n${dirty}`);
	// Before the first move: Git would stop on this one with the others done.
	// A case-only rename finds its own file on macOS and Windows.
	const taken = moves.find(
		({ from, to }) => from.toLowerCase() !== to.toLowerCase() && fs.existsSync(path.join(ROOT, to))
	);
	if (taken) throw new Error(`${taken.to} already exists.`);
	for (const { from, to } of moves) {
		fs.mkdirSync(path.dirname(path.join(ROOT, to)), { recursive: true });
		git(['mv', '--', from, to]);
	}
	for (const { file, text } of rewrites) fs.writeFileSync(path.join(ROOT, file), text);
	if (opts.touched) fs.writeFileSync(opts.touched, rewrites.map((r) => `${r.file}\n`).join(''));
}

try {
	main();
} catch (error) {
	console.error(`split-folder: ${error.message}`);
	process.exitCode = 1;
}
