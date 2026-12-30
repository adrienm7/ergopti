// tools/lib/modules/path-rewrites.cjs

/**
 * ==============================================================================
 * MODULE: Moved Path Rewrites
 * DESCRIPTION:
 * Follows moved files through a text, in every spelling the repository uses for a
 * path. Nothing here reads or writes the repository, so test-split-folder.cjs holds
 * each spelling on invented trees.
 *
 * FEATURES & RATIONALE:
 * 1. From the root: a plain path, a path id in a template or a call, a list of
 *    segments, a shell variable before it, the escapes of a regular expression.
 * 2. From the file: its ../ chains, its path.join hops from __dirname, its
 *    Python parents[n], when the file itself moved as well.
 * 3. Left as written: a chain that leads to no tracked file. A script that writes
 *    a file for another folder holds such lines.
 * 4. Listed for a person: a name still written without its new folder.
 * ==============================================================================
 */

'use strict';

const posix = require('node:path').posix;
const { outsideHistory } = require('./moved-text.cjs');

/** How far back a folder's name is looked for before a pattern. */
const LONGEST_FOLDER = 80;
/** What a reference may leave out of a script's name. */
const IMPLIED_EXTENSIONS = ['.cjs', '.js', '.mjs', '.json'];

const targets = new WeakMap();
/**
 * The folders the moved files went to, with those above them. One may have the name
 * of a moved file without its extension: kit/box.cjs, and kit/box/ after the split.
 * @param {Map<string, string>} places Old to new.
 * @returns {Set<string>}
 */
function foldersOf(places) {
	if (targets.has(places)) return targets.get(places);
	const folders = new Set();
	for (const to of places.values())
		for (let dir = posix.dirname(to); dir !== '.'; dir = posix.dirname(dir)) folders.add(dir);
	targets.set(places, folders);
	return folders;
}

/**
 * Finds a moved file from a reference that may omit its extension.
 * @param {Map<string, string>} places Old to new.
 * @param {string} old The path as referenced.
 * @returns {string|null} The new path, spelled as the reference was, or null.
 */
function placeOf(places, old) {
	if (places.has(old)) return places.get(old);
	if (foldersOf(places).has(old)) return null;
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
 * @returns {{re: RegExp, whole: boolean, root: string, marks: string[]}[]} `whole` when the
 *   folder itself is part of the match, so the new path may leave it; `root` is the folder
 *   that stands before the name otherwise; every match holds each of `marks`.
 */
function spellings(folder, ids) {
	const at = escapeRegExp(folder);
	const next = '\\k<q>\\s*,\\s*\\k<q>';
	const pieces = (dir) => dir.split('/').map(escapeRegExp).join(`(?:/|${next})`);
	const root = '\\$\\{?\\w+\\}?/|\\$\\((?:pwd|git rev-parse --show-toplevel)\\)/';
	const name = '(?<name>[\\w.@-]+)';
	const list = [
		{ re: `(?<head>(?<![\\w@$.\\-/])(?:\\./)?)${at}/${name}`, whole: true, marks: [`${folder}/`] },
		// A step that runs in a folder climbs to the root first.
		{
			re: `(?<head>(?<![\\w@$.\\-/])(?:\\.\\./)+)${at}/${name}`,
			whole: true,
			marks: [`${folder}/`]
		},
		{ re: `(?<head>${root}|['"]/)${at}/${name}`, whole: true, marks: [`${folder}/`] },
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
		const marks = [id, posix.basename(between)];
		list.push(
			{
				re: `(?<head>\\{${key}\\}(?:['"]\\)\\}?(?:\\s*\\+\\s*['"])?)?/)${slash}${name}`,
				root: dir,
				marks
			},
			{ re: `(?<head>(?:rel|abs)\\(['"]${key}['"]\\)\\}/)${slash}${name}`, root: dir, marks },
			{
				re: `(?<head>(?:rel|abs)\\(['"]${key}['"]\\)\\s*\\+\\s*['"]/)${slash}${name}`,
				root: dir,
				marks
			},
			{ re: `(?<head>(?<q>['"])${key}${next})${listed}${name}(?=\\k<q>)`, root: dir, marks }
		);
	}
	return list.map(
		({ re, whole = false, root: from = folder, marks = [posix.basename(folder)] }) => ({
			re: new RegExp(re, 'g'),
			marks,
			whole,
			root: from
		})
	);
}

/**
 * Rewrites the spellings that start at the repository root or at an id: a plain
 * path, an `{id}` template, a rel() or abs() call and a list of path segments.
 * @param {string} text
 * @param {Map<string, string>} places Old to new.
 * @param {{folder: string, re: RegExp, whole: boolean, root: string}[]} patterns
 * @returns {string}
 */
function rewriteRooted(text, places, patterns) {
	let out = text;
	for (const { folder, re, whole, root } of patterns)
		out = out.replace(re, (match, ...rest) => {
			const { head, name } = rest.at(-1);
			const [word, tail] = splitTail(name);
			const to = placeOf(places, `${folder}/${word}`);
			if (!to || !(whole || to.startsWith(`${root}/`))) return match;
			return head + (whole ? to : to.slice(root.length + 1)) + tail;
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

/**
 * Rewrites the Windows spelling of a repository path, with one or more backslashes.
 * @param {string} text
 * @param {Map<string, string>} places Old to new.
 * @param {string[]} folders The folders the map empties.
 * @returns {string}
 */
function rewriteBackslashed(text, places, folders) {
	let out = text;
	for (const folder of folders) {
		const [first, ...others] = folder.split('/').map(escapeRegExp);
		const middle = others.map((part) => `${part}\\1`).join('');
		const re = new RegExp(`(?<![\\w@$.-])${first}(\\\\+)${middle}([\\w@-]+(?:\\.[\\w-]+)+)`, 'g');
		out = out.replace(re, (match, slash, name) => {
			const to = placeOf(places, `${folder}/${name}`);
			return to ? to.split('/').join(slash) : match;
		});
	}
	return out;
}

const stems = new WeakMap();
/**
 * The crowded folders whose moved files a text may name. Every spelling below holds
 * the file's name up to its first dot, so a folder no such word leads to is skipped:
 * a map of many folders is read in seconds.
 * @param {string} text
 * @param {Map<string, string>} places Old to new.
 * @returns {Set<string>}
 */
function namedFolders(text, places) {
	if (!stems.has(places)) {
		const known = new Map();
		for (const file of places.keys()) {
			const [stem] = posix.basename(file).match(/[\w@-]+/) || [''];
			if (!known.has(stem)) known.set(stem, new Set());
			known.get(stem).add(posix.dirname(file));
		}
		stems.set(places, known);
	}
	const known = stems.get(places);
	const found = new Set();
	for (const word of new Set(text.match(/[\w@-]+/g)))
		for (const folder of known.get(word) || []) found.add(folder);
	return found;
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
	// A chain of dots alone climbs from the file. One that ends with a slash is text to
	// compare or to join, such as a refusal of « ../ » in a foreign path; one that
	// leads nowhere belongs to another folder, such as a line of a file the script writes.
	const climbs = chain.startsWith('..') && (anchored || /^\.\.(?:\/\.\.)*$/.test(chain));
	const names = /[^./]/.test(chain) && resolves(full);
	const isOwn = oldDir !== newDir && (climbs || names);
	return place || isOwn ? spelled(posix.relative(newDir, place || full), chain) : null;
}

/**
 * Re-points the hops a Python file counts from itself.
 * @param {string} text
 * @param {number} depth How many folders deeper the file went; negative when higher.
 * @returns {string}
 */
function climbFromPython(text, depth) {
	// A program held in a string spells the module out where its host imports Path.
	const isHost = /^from pathlib import .*\bPath\b/m.test(text);
	const own = isHost ? '(?<!pathlib\\.)\\bPath' : '\\bPath';
	const resolved = `(${own}\\(__file__\\)(?:\\.resolve\\(\\))?`;
	let out = text;
	out = out.replace(
		new RegExp(`${resolved}\\.parents\\[)(\\d+)(?=\\])`, 'g'),
		(match, head, level) => (level === '0' ? match : head + (Number(level) + depth))
	);
	if (depth > 0)
		out = out.replace(
			/(?:os\.path\.dirname\(){2,}os\.path\.abspath\(__file__\)\)+/g,
			(match) => 'os.path.dirname('.repeat(depth) + match + ')'.repeat(depth)
		);
	out = out.replace(
		new RegExp(`${resolved})((?:\\.parent){2,})(?!s)`, 'g'),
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
	// A file an earlier run moved already writes its links from its new folder.
	const followed = (chain) => {
		const next = late && placeOf(places, posix.join(newDir, chain));
		return next ? spelled(posix.relative(newDir, next), chain) : null;
	};
	const point = (chain, anchored = false) =>
		followed(chain) || repoint(chain, oldDir, newDir, places, exists, late, anchored);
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
	// A name built after the dots ('../{}/') is no path this can follow, and a path
	// after $ORIGIN or @loader_path starts at the built program.
	const relative =
		/(?<![\w.*\\])(?<!(?:\$ORIGIN|@\w+_path)\/)\.\.?\/(?:[\w@.-]+\/)*[\w@.-]*(?![\w@.{$<%*-])/g;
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
 * Tells whether a text can match a pattern. The patterns share few marks: each is looked
 * for once, since a long record is read for thousands of patterns.
 * @param {string} text
 * @param {Set<string>} named The folders whose moved files the text names.
 * @returns {(pattern: {folder: string, marks: string[]}) => boolean}
 */
function heldBy(text, named) {
	const answers = new Map();
	const holds = (mark) => {
		if (!answers.has(mark)) answers.set(mark, text.includes(mark));
		return answers.get(mark);
	};
	return ({ folder, marks }) => named.has(folder) && marks.every(holds);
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
	const named = namedFolders(text, places);
	if (oldFile === newFile && !late && !named.size) return text;
	// Many folders may hold a file of one name: only those the text spells are read for.
	const folders = [...named];
	const near = patterns.filter(heldBy(text, named));
	const spelledIn = (plain) => folders.filter((folder) => plain.includes(`${folder}/`));
	const escaped = spelledIn(text.replace(/\\+/g, ''));
	const backslashed = spelledIn(text.replace(/\\+/g, '/'));
	const rooted = (part) =>
		rewriteBackslashed(
			rewriteEscaped(rewriteRooted(part, places, near), places, escaped),
			places,
			backslashed
		);
	return outsideHistory(
		text,
		(part) => rewriteRelative(rooted(part), oldFile, newFile, places, exists, late),
		oldFile
	);
}

/**
 * The lines of code that name a moved file without its new folder, or a pattern over
 * a folder the moves emptied, for a person to read. A comment that gives a bare
 * name stays right, and so does a file beside the moved one.
 * @param {string} text
 * @param {string} dir The folder of the text's file.
 * @param {{names: Map<string, string>, emptied: string[]}} moved Each moved name with
 *   its new folder, and the folders the moves emptied.
 * @returns {{line: number, text: string}[]}
 */
function bareMentions(text, dir, { names, emptied: folders }) {
	const out = [];
	const add = (index, line) => out.push({ line: index + 1, text: line.trim() });
	for (const [index, line] of text.split('\n').entries()) {
		if (/^\s*(?:#|\/\/|\/?\*|--|;|<!--)/.test(line)) continue;
		for (const { 0: match, index: start } of line.matchAll(/[\w@-][\w.@-]*/g)) {
			const folder = names.get(splitTail(match)[0]);
			if (!folder || folder === dir) continue;
			if (!line.slice(0, start).endsWith(`${posix.basename(folder)}/`)) add(index, line);
		}
		// The slash first: a class before it would scan a minified line again and again.
		for (const { 0: match, index: start } of line.matchAll(/\/[\w-]*\*[\w.*{,}-]*/g)) {
			const before = line.slice(Math.max(0, start - LONGEST_FOLDER), start).replace(/\}$/, '');
			const over = folders.some((folder) =>
				new RegExp(`(?:^|[^\\w-])${escapeRegExp(posix.basename(folder))}$`).test(before)
			);
			if (over && !match.includes('**')) add(index, line);
		}
	}
	return out;
}

module.exports = { bareMentions, emptied, namedFolders, rewriteFile, rootedPatterns };
