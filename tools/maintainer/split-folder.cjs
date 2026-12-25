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
 *   --map      rows of `old path<TAB>new path`. An old path may hold one `*` in
 *              its last segment; the new side is then a folder ending in `/`.
 *              An exact row wins over a `*` row, and the first `*` row wins.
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
const { globToRegExp, readText } = require('../lib/literal-ratchet.cjs');
const { gitPaths } = require('../lib/git-paths.cjs');
const { outsideHistory } = require('./move-folder.cjs');

const ROOT = repoPaths.REPO_ROOT;
/** What a reference may leave out of a script's name. */
const IMPLIED_EXTENSIONS = ['.cjs', '.js', '.mjs', '.json'];
const posix = path.posix;

/**
 * Reads the rows of a move map.
 * @param {string} text Its content; blank lines and lines opened by # are skipped.
 * @returns {{from: string, to: string}[]} The rows, in order.
 * @throws {Error} On a malformed row or a path given twice.
 */
function parseMap(text) {
	const rows = [];
	const seen = new Set();
	for (const [index, line] of text.split('\n').entries()) {
		if (!line.trim() || line.startsWith('#')) continue;
		const cells = line.split('\t');
		const [from, to] = cells;
		const at = `line ${index + 1}`;
		if (cells.length !== 2 || !from || !to)
			throw new Error(`${at}: expected "old path<TAB>new path".`);
		if (seen.has(from)) throw new Error(`${at}: ${from} is given twice.`);
		seen.add(from);
		if (posix.dirname(from).includes('*') || from.split('*').length > 2)
			throw new Error(`${at}: one * at most, in the last segment.`);
		if (from.includes('*') !== to.endsWith('/'))
			throw new Error(`${at}: a * row, and only a * row, goes to a folder ending in "/".`);
		rows.push({ from, to });
	}
	return rows;
}

/**
 * The place of every file the map moves, tracked or already moved.
 * @param {{from: string, to: string}[]} rows The map.
 * @param {string[]} tracked Repository-relative tracked files.
 * @returns {{places: Map<string, string>, moves: {from: string, to: string}[]}}
 *   `places` gives old to new for the references; `moves` the files still to move.
 * @throws {Error} When two files take one place, or a file sits at both places.
 */
function planSplit(rows, tracked) {
	const present = new Set(tracked);
	const exact = rows.filter((row) => !row.from.includes('*'));
	const globs = rows
		.filter((row) => row.from.includes('*'))
		.map((row) => ({ ...row, dir: posix.dirname(row.from), re: globToRegExp(row.from) }));
	const places = new Map(exact.map((row) => [row.from, row.to]));
	for (const file of tracked) {
		if (places.has(file)) continue;
		const row = globs.find(({ dir, re }) => posix.dirname(file) === dir && re.test(file));
		if (row) places.set(file, row.to + posix.basename(file));
	}
	// A file moved earlier by a * row keeps its old name known to late references.
	for (const { from, to, re } of globs)
		for (const file of tracked) {
			if (`${posix.dirname(file)}/` !== to) continue;
			const old = `${posix.dirname(from)}/${posix.basename(file)}`;
			if (re.test(old) && !places.has(old)) places.set(old, file);
		}
	const owners = new Map();
	const moves = [];
	for (const [from, to] of places) {
		if (owners.has(to)) throw new Error(`${from} and ${owners.get(to)} both go to ${to}.`);
		owners.set(to, from);
		if (!present.has(from)) {
			if (!present.has(to)) throw new Error(`${from}: neither it nor ${to} is tracked.`);
			continue;
		}
		if (present.has(to)) throw new Error(`${from} and ${to} both exist: merge them by hand.`);
		moves.push({ from, to });
	}
	return { places, moves };
}

/**
 * Finds a moved file from a reference that may omit its extension.
 * @param {Map<string, string>} places Old to new.
 * @param {string} old The path as referenced.
 * @returns {string|null} The new path, spelled as the reference was, or null.
 */
function placeOf(places, old) {
	if (places.has(old)) return places.get(old);
	for (const extension of IMPLIED_EXTENSIONS) {
		const to = places.get(old + extension);
		if (to) return to.slice(0, -extension.length);
	}
	return null;
}

/** A path without the punctuation a sentence puts after it. */
function splitTail(text) {
	const tail = /[./]*$/.exec(text)[0];
	return [text.slice(0, text.length - tail.length), tail];
}

/** A text as a literal inside a regular expression. */
const escapeRegExp = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

/**
 * The spellings of a file of one folder that start at the repository root or at
 * a path id. Each pattern captures what stands before the name, then the name.
 * @param {string} folder The crowded folder.
 * @param {Record<string, string>} ids Path ids and their folders.
 * @returns {{re: RegExp, whole: boolean}[]} `whole` when the folder itself is
 *   part of the match, so the new path may leave it.
 */
function spellings(folder, ids) {
	const at = escapeRegExp(folder);
	const next = '\\k<q>\\s*,\\s*\\k<q>';
	const pieces = (dir) => dir.split('/').map(escapeRegExp).join(`(?:/|${next})`);
	const root = '\\$\\{?\\w+\\}?/|\\$\\((?:pwd|git rev-parse --show-toplevel)\\)/';
	const name = '(?<name>[\\w.@-]+)';
	const list = [
		{ re: `(?<head>(?<![\\w@$.\\-/])(?:\\./)?)${at}/${name}`, whole: true },
		{ re: `(?<head>${root}|['"]/)${at}/${name}`, whole: true },
		{ re: `(?<head>(?<q>['"])${pieces(folder)}${next})${name}(?=\\k<q>)` }
	];
	// A loader rooted at the parent folder is given the rest: 'lint/x' or 'lint', 'x'.
	const last = escapeRegExp(posix.basename(folder));
	list.push({ re: `(?<head>(?<q>['"\`])${last}(?:/|${next}))${name}(?=\\k<q>)` });
	for (const [id, dir] of Object.entries(ids)) {
		// An id of a folder above reaches the file through the folders between.
		if (folder !== dir && !folder.startsWith(`${dir}/`)) continue;
		const between = folder.slice(dir.length + 1);
		const slash = between ? `${escapeRegExp(between)}/` : '';
		const listed = between ? `${pieces(between)}(?:/|${next})` : '';
		const key = escapeRegExp(id);
		list.push(
			{ re: `(?<head>\\{${key}\\}/${slash})${name}` },
			{ re: `(?<head>(?:rel|abs)\\(['"]${key}['"]\\)\\}/${slash})${name}` },
			{ re: `(?<head>(?:rel|abs)\\(['"]${key}['"]\\)\\s*\\+\\s*['"]/${slash})${name}` },
			{ re: `(?<head>(?<q>['"])${key}${next}${listed})${name}(?=\\k<q>)` }
		);
	}
	return list.map(({ re, whole = false }) => ({ re: new RegExp(re, 'g'), whole }));
}

/**
 * Rewrites the spellings that start at the repository root or at an id: a plain
 * path, an `{id}` template, a rel() or abs() call and a list of path segments.
 * @param {string} text
 * @param {Map<string, string>} places Old to new.
 * @param {{folder: string, re: RegExp, whole: boolean}[]} patterns
 * @returns {string}
 */
function rewriteRooted(text, places, patterns) {
	let out = text;
	for (const { folder, re, whole } of patterns)
		out = out.replace(re, (match, ...rest) => {
			const { head, name } = rest.at(-1);
			const [word, tail] = splitTail(name);
			const to = placeOf(places, `${folder}/${word}`);
			if (!to || !(whole || to.startsWith(`${folder}/`))) return match;
			return head + (whole ? to : to.slice(folder.length + 1)) + tail;
		});
	return out;
}

/**
 * Rewrites the paths a regular expression spells, with escaped dots and, in a
 * literal one, escaped slashes. The new path keeps the escapes of the old one.
 * @param {string} text
 * @param {Map<string, string>} places Old to new.
 * @param {string[]} folders The folders the map empties.
 * @returns {string}
 */
function rewriteEscaped(text, places, folders) {
	let out = text;
	for (const folder of folders) {
		const [first, ...others] = folder.split('/').map(escapeRegExp);
		const re = new RegExp(
			`(?<![\\w@$.-])${first}(\\\\*/)${others.map((part) => `${part}\\1`).join('')}([\\w@-]+(?:(\\\\+)\\.[\\w-]+)+)`,
			'g'
		);
		out = out.replace(re, (match, slash, name, dot) => {
			const to = placeOf(places, `${folder}/${name.replaceAll(`${dot}.`, '.')}`);
			return to ? to.replaceAll('.', `${dot}.`).replaceAll('/', slash) : match;
		});
	}
	return out;
}

/** The folders the map empties. */
const emptied = (places) => [...new Set([...places.keys()].map((file) => posix.dirname(file)))];

/** The patterns of every folder the map empties. */
function rootedPatterns(places, ids) {
	return emptied(places).flatMap((folder) =>
		spellings(folder, ids).map((spelling) => ({ folder, ...spelling }))
	);
}

/** A relative path as a require wants it, with the closing slash of the one it replaces. */
function spelled(relative, chain) {
	const link = relative || '.';
	return (link.startsWith('.') ? link : `./${link}`) + (chain.endsWith('/') ? '/' : '');
}

/**
 * Re-points a path resolved from a file's own folder.
 * @param {string} chain The relative path as written, with / separators.
 * @param {string} oldDir The file's folder before the split.
 * @param {string} newDir Its folder after it.
 * @param {Map<string, string>} places Old to new.
 * @param {(p: string) => boolean} exists True for a tracked file or folder.
 * @param {boolean} late The file moved in an earlier run: only a chain that is
 *   broken from its new place, and right from its old one, was written late.
 * @param {boolean} anchored The code joins the chain to its own folder, so it moves
 *   even when it names a file not written yet.
 * @returns {string|null} The new chain, or null to leave it as written.
 */
function repoint(chain, oldDir, newDir, places, exists, late, anchored) {
	const resolves = (p) => exists(p) || IMPLIED_EXTENSIONS.some((e) => exists(p + e));
	const from = (dir) => posix.normalize(posix.join(dir, chain)).replace(/\/$/, '');
	const full = from(oldDir);
	if (full.startsWith('..')) return null;
	const place = placeOf(places, full);
	if (late && (resolves(from(newDir)) || !(place || resolves(full)))) return null;
	// A chain of dots alone climbs from the file; one that leads nowhere belongs to
	// another folder, such as a line of a file the script writes.
	const climbs = chain.startsWith('..') && (anchored || /^[./]+$/.test(chain));
	const isOwn = oldDir !== newDir && (climbs || resolves(full));
	return place || isOwn ? spelled(posix.relative(newDir, place || full), chain) : null;
}

/**
 * Re-points the hops a Python file counts from itself.
 * @param {string} text
 * @param {number} depth How many folders deeper the file went; negative when higher.
 * @returns {string}
 */
function climbFromPython(text, depth) {
	let out = text;
	out = out.replace(
		/(__file__\)(?:\.resolve\(\))?\.parents\[)(\d+)(?=\])/g,
		(match, head, level) => (level === '0' ? match : head + (Number(level) + depth))
	);
	if (depth > 0)
		out = out.replace(
			/(?:os\.path\.dirname\(){2,}os\.path\.abspath\(__file__\)\)+/g,
			(match) => 'os.path.dirname('.repeat(depth) + match + ')'.repeat(depth)
		);
	out = out.replace(
		/(__file__\)(?:\.resolve\(\))?)((?:\.parent){2,})(?!s)/g,
		(match, head, chain) =>
			depth > 0 ? head + chain + '.parent'.repeat(depth) : head + chain.slice(0, depth * 7)
	);
	return out;
}

/**
 * Re-points what a file reaches from its own folder.
 * @param {string} text
 * @param {string} oldFile Its path before the split.
 * @param {string} newFile Its path after it.
 * @param {Map<string, string>} places Old to new.
 * @param {(p: string) => boolean} exists True for a tracked file or folder.
 * @param {boolean} late True for a file an earlier run moved.
 * @returns {string}
 */
function rewriteRelative(text, oldFile, newFile, places, exists, late) {
	const oldDir = posix.dirname(oldFile);
	const newDir = posix.dirname(newFile);
	const point = (chain, anchored = false) =>
		repoint(chain, oldDir, newDir, places, exists, late, anchored);
	const dirname =
		/(__dirname|import\.meta\.dirname|fileURLToPath\(import\.meta\.url\)\)|os\.path\.dirname\(os\.path\.abspath\(__file__\)\))((?:\s*,\s*(['"])(?:(?!\3)[^\\\n])*\3)+)/g;
	const held = [];
	let out = text.replace(dirname, (match, name, list) => {
		const quote = /['"]/.exec(list)[0];
		const parts = [...list.matchAll(/(['"])((?:(?!\1).)*)\1/g)].map((m) => m[2]);
		const to = point(parts.join('/'), true);
		let done = match;
		if (to) {
			const hops = to.replace(/^\.\//, '').split('/');
			const joined = parts.length === 1 ? [hops.join('/')] : hops;
			done = `${name}, ${joined.map((part) => quote + part + quote).join(', ')}`;
		}
		held.push(done);
		return `\0${held.length - 1}\0`;
	});
	// A name built after the dots ('../{}/') is no path this can follow.
	const relative = /(?<![\w.*])\.\.?\/(?:[\w@.-]+\/)*[\w@.-]*(?![\w@.{$<%*-])/g;
	out = out.replace(relative, (match) => {
		const [chain, tail] = /^[./]+$/.test(match) ? [match, ''] : splitTail(match);
		const to = point(chain);
		return to ? to + tail : match;
	});
	// PowerShell's own separator, from the folder of the script.
	if (oldFile.endsWith('.ps1'))
		out = out.replace(/(?<=['"])\.\.(?:\\[\w@.-]+)*(?=['"])/g, (match) => {
			const to = point(match.replaceAll('\\', '/'));
			return to ? to.replaceAll('/', '\\') : match;
		});
	const depth = newDir.split('/').length - oldDir.split('/').length;
	if (!late && depth && newFile.endsWith('.py')) out = climbFromPython(out, depth);
	return out.replace(/\0(\d+)\0/g, (_, index) => held[Number(index)]);
}

/**
 * Rewrites every reference of one file.
 * @param {string} text
 * @param {string} oldFile Its path before the split.
 * @param {string} newFile Its path after it.
 * @param {{places: Map<string, string>, patterns: object[], exists: (p: string) => boolean, late?: boolean}} context
 * @returns {string}
 */
function rewriteFile(text, oldFile, newFile, { places, patterns, exists, late = false }) {
	const folders = emptied(places);
	const rooted = (part) => rewriteEscaped(rewriteRooted(part, places, patterns), places, folders);
	return outsideHistory(
		text,
		(part) => rewriteRelative(rooted(part), oldFile, newFile, places, exists, late),
		oldFile
	);
}

/**
 * The lines of code that name a moved file without its new folder, for a person to
 * read. A comment that gives a bare name stays right.
 * @param {string} text
 * @param {Map<string, string>} folders Each moved name and its new folder's name.
 * @returns {{line: number, text: string}[]}
 */
function bareMentions(text, folders) {
	const out = [];
	for (const [index, line] of text.split('\n').entries())
		for (const { 0: match, index: start } of line.matchAll(/[\w@-][\w.@-]*/g)) {
			const folder = folders.get(splitTail(match)[0]);
			const isProse = /^\s*(?:#|\/\/|\/?\*|--|;|<!--)/.test(line);
			if (folder && !isProse && !line.slice(0, start).endsWith(`${folder}/`))
				out.push({ line: index + 1, text: line.trim() });
		}
	return out;
}

function git(args) {
	const out = spawnSync('git', args, { cwd: ROOT, encoding: 'utf8', windowsHide: true });
	if (out.error) throw out.error;
	if (out.status !== 0) throw new Error(`git ${args[0]} failed: ${out.stderr}`);
	return out.stdout;
}

/**
 * Parses the command line.
 * @param {string[]} argv
 * @returns {{map: string, apply: boolean, touched: string|null}}
 */
function parseArgs(argv) {
	const opts = { map: null, apply: false, touched: null };
	for (let i = 0; i < argv.length; i++) {
		if (argv[i] === '--apply') opts.apply = true;
		else if (argv[i] === '--map' || argv[i] === '--touched') {
			if (i + 1 >= argv.length) throw new Error(`${argv[i]} needs a value.`);
			opts[argv[i].slice(2)] = argv[++i];
		} else throw new Error(`Unknown argument ${argv[i]}.`);
	}
	if (!opts.map) throw new Error('Give the move map with --map.');
	return opts;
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
 * @returns {{rewrites: {file: string, text: string}[], mentions: {file: string, line: number, text: string}[]}}
 */
function followReferences(tracked, moves, places, mapRel) {
	const known = knownPaths(tracked);
	const context = {
		places,
		patterns: rootedPatterns(places, repoPaths.ids),
		exists: (p) => known.has(p)
	};
	const target = new Map(moves.map(({ from, to }) => [from, to]));
	const origin = new Map([...places].map(([from, to]) => [to, from]));
	const history = repoPaths.manifest.history.map((glob) => globToRegExp(repoPaths.expand(glob)));
	// A sibling keeps its bare name when both files went to one folder.
	const beyond = (dir) =>
		new Map(
			[...places.values()]
				.filter((file) => posix.dirname(file) !== dir)
				.map((file) => [posix.basename(file), posix.basename(posix.dirname(file))])
		);
	const rewrites = [];
	const mentions = [];
	for (const file of tracked) {
		if (file === mapRel || history.some((re) => re.test(file))) continue;
		const text = readText(file);
		if (text === null) continue;
		const now = target.get(file) || file;
		const late = !target.has(file) && origin.has(file);
		const before = late ? origin.get(file) : file;
		const out = rewriteFile(text, before, now, { ...context, late });
		if (out !== text) rewrites.push({ file: now, text: out });
		if (/\.(cjs|mjs|js|py|sh|ps1|lua|json|toml|ya?ml)$/.test(file))
			for (const hit of bareMentions(out, beyond(posix.dirname(now))))
				mentions.push({ file: now, ...hit });
	}
	return { rewrites, mentions };
}

function main() {
	const opts = parseArgs(process.argv.slice(2));
	const tracked = gitPaths(ROOT, ['ls-files', '-z']);
	const { places, moves } = planSplit(parseMap(fs.readFileSync(opts.map, 'utf8')), tracked);
	const mapRel = posix.relative(ROOT, path.resolve(opts.map).replaceAll('\\', '/'));

	const { rewrites, mentions } = followReferences(tracked, moves, places, mapRel);
	console.log(opts.apply ? 'Splitting:' : 'Dry run (add --apply to act):');
	console.log(`  ${moves.length} files to move, ${places.size - moves.length} already in place`);
	console.log(`  ${rewrites.length} files with references to rewrite`);
	console.log(`Names without their new folder, to read by hand: ${mentions.length}`);
	for (const { file, line, text } of mentions) console.log(`  ${file}:${line}: ${text}`);
	if (!opts.apply) return;

	const dirty = moves.length
		? git(['status', '--porcelain', '--', ...moves.map((m) => m.from)])
		: '';
	if (dirty.trim()) throw new Error(`Commit or discard these changes first:\n${dirty}`);
	for (const { from, to } of moves) {
		fs.mkdirSync(path.dirname(path.join(ROOT, to)), { recursive: true });
		git(['mv', '--', from, to]);
	}
	for (const { file, text } of rewrites) fs.writeFileSync(path.join(ROOT, file), text);
	if (opts.touched) fs.writeFileSync(opts.touched, rewrites.map((r) => `${r.file}\n`).join(''));
}

if (require.main === module) {
	try {
		main();
	} catch (error) {
		console.error(`split-folder: ${error.message}`);
		process.exitCode = 1;
	}
}

module.exports = { parseMap, planSplit, rootedPatterns, rewriteFile, bareMentions };
