// tools/maintainer/underscores/name-reader.cjs

/**
 * ==============================================================================
 * MODULE: Renamed Names In A Text
 * DESCRIPTION:
 * Rewrites the names of renamed files and folders in a text. A name with a hyphen is
 * often a plain word as well (`tap-hold`), so a name is only taken where the text
 * shows that it is a path.
 *
 * FEATURES & RATIONALE:
 * 1. A file name with its extension is enough by itself, unless a file that keeps
 *    its hyphen has the same one.
 * 2. A folder, or a script without its extension, needs a neighbor: the folder before
 *    it or the name after it, joined by a slash or given as the next argument.
 * 3. A name with a hole (`test-*.cjs`, `build-${kind}.sh`) is read as a pattern: it
 *    changes when it matches renamed files and no other.
 * 4. A package name and an address of another site are never read.
 * 5. What it cannot decide is told, for a person to write an edit.
 * ==============================================================================
 */

'use strict';

const posix = require('node:path').posix;
const { underscored } = require('./hyphen-rules.cjs');

/** How much of the text before and after a name can show its neighbor. */
const AROUND = 160;
const WORD = /[\w.]*\w(?:-+[\w.]*\w)+/g;
const EXTENSIONS =
	'cjs|mjs|js|ts|json|sh|py|ps1|yml|md|tsv|txt|toml|lua|ahk|svelte|css|png|c|cpp|hpp|h|swift';
// What stands for any text in a name: a glob, a template, a regular expression, a sum.
const HOLE = String.raw`\.[*+]|\[(?:\\\w|[\w.-])+\][+*]|\*|\$\{[^{}\n]*\}|\$\w+|\$&|\{[a-z_]*\}|<[a-z_-]+>|%s|(?:'\s*\+\s*[\w.]+\s*\+\s*'|"\s*\+\s*[\w.]+\s*\+\s*")`;
const PATTERN = new RegExp(
	`(?<![\\w.-])(?:${HOLE}|[\\w-]|\\.(?![*+]))+\\\\{0,2}\\.(?:(?:${EXTENSIONS})\\b|(?:c\\?|\\[cm\\]\\??)js\\b|\\((?:\\?:)?(?:\\w+\\|)+\\w+\\))`,
	'g'
);
// A folder that may be there or not: `${isNative ? 'native/' : ''}`.
const OPTIONAL_FOLDER = /^\$\{[^{}\n]*\/['"][^{}\n]*\}/;
const HOLES = new RegExp(String.raw`${HOLE}|c\?|\[cm\]\??|\((?:\?:)?(?:\w+\|)+\w+\)`, 'g');
// The end of the run of a path before a name: an address, a package, a dependency.
const FOREIGN =
	/(?:@[\w-]+|node_modules|https?:\/\/(?!github\.com\/[\w-]+\/ergopti\/(?:blob|tree|raw)\/)[\w.-]+)(?:\/[\w.@$*+-]*)*\/?$/;
const LETTERS_AND_HYPHEN = /[a-z]\w*-|-\w*[a-z]/i;
const SEPARATOR = String.raw`(?:\\{0,2}\/|\\{1,4}|['"\x60]\s*,\s*['"\x60])`;
const BEFORE = new RegExp(`((?:[\\w.@$+-]|\\{[\\w.]+\\}|\\$\\{[^{}]*\\})*)${SEPARATOR}$`);
const AFTER = new RegExp(`^${SEPARATOR}([\\w.@$+-]+)`);

// The argument of a call that builds a path, after one that is not a text.
const JOINED = /(?:\b(?:join|resolve|rel|abs)|copyFileSync)\((?:[^()'"`]*,\s*)['"`]$/;

const escaped = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
/** A name with each of its extensions removed in turn: a.test.cjs, a.test, a. */
function shortNames(name) {
	const names = [name];
	for (let at = name.lastIndexOf('.'); at > 0; at = name.lastIndexOf('.', at - 1))
		names.push(name.slice(0, at));
	return names;
}

/**
 * What the tree says of each name with a hyphen.
 * @param {string[]} tracked Every tracked file, by its former path.
 * @param {Map<string, string>} moves Old to new.
 * @param {Record<string, string>} ids Path ids and their former folders.
 * @param {{idFolders?: string[], given?: string[]}} [named] Folders whose children give
 *   their name to what they describe, and other names of that kind: a string that spells
 *   one is that name, in any file.
 */
function createIndex(tracked, moves, ids, { idFolders = [], given = [] } = {}) {
	const names = new Map();
	const pairs = new Map();
	const paths = new Map();
	const note = (map, key, isRenamed) => {
		const entry = map.get(key) || { renamed: false, kept: false };
		entry[isRenamed ? 'renamed' : 'kept'] = true;
		map.set(key, entry);
	};
	for (const file of tracked) {
		const old = file.split('/');
		const now = (moves.get(file) ?? file).split('/');
		for (const [at, name] of old.entries()) {
			const isFile = at === old.length - 1;
			const isRenamed = now[at] !== name;
			const folder = old.slice(0, at).join('/');
			for (const short of isFile ? shortNames(name) : [name]) {
				if (name.includes('-')) {
					note(names, short, isRenamed);
					note(paths, folder ? `${folder}/${short}` : short, isRenamed);
				}
				if (at > 0 && `${old[at - 1]}${name}`.includes('-')) {
					const pair = `${old[at - 1]}/${short}`;
					if (name.includes('-')) note(pairs, `>${pair}`, isRenamed);
					if (old[at - 1].includes('-')) note(pairs, `<${pair}`, now[at - 1] !== old[at - 1]);
				}
			}
		}
	}
	const files = [...new Set(tracked.map((file) => posix.basename(file)))].filter((name) =>
		name.includes('-')
	);
	return {
		names,
		pairs,
		paths,
		files,
		ids,
		strings: new Set([...childNames(moves, idFolders), ...given])
	};
}

/** The renamed children of some folders, a file by its name before the first dot. */
function childNames(moves, folders) {
	const names = new Set();
	for (const file of moves.keys())
		for (const folder of folders)
			if (file.startsWith(`${folder}/`))
				names.add(
					file
						.slice(folder.length + 1)
						.split('/')[0]
						.split('.')[0]
				);
	return names;
}

/** true to rename, false to keep, null when the evidence says both or nothing. */
const verdictOf = (entry) => (!entry || entry.renamed === entry.kept ? null : entry.renamed);

/** The folder an expression names: a path id, or its own last part. */
function folderOf(text, ids) {
	const id = text.replace(/^\{|\}$/g, '');
	return Object.hasOwn(ids, id) ? posix.basename(ids[id]) : text;
}

/** What the path before a name says when it starts at a path id: `${rel('tools')}/a/`. */
const ROOTED =
	/\b(?:rel|abs)\('([\w.]+)'\)(?:\}\/|,\s*'|\s*\+\s*'\/)((?:[\w.@-]+(?:\/|'\s*,\s*'))*)$/;
function rootedVerdict(before, name, { ids, paths }) {
	const [, id, chain] = ROOTED.exec(before) ?? [];
	if (id === undefined || !Object.hasOwn(ids, id)) return null;
	return verdictOf(paths.get(posix.join(ids[id], chain.replace(/'\s*,\s*'/g, '/'), name)));
}

/** What the relative chain before a name says, resolved from the file's folder. */
function relativeVerdict(before, name, folder, { paths }) {
	const chain =
		/(?:^|[^\w.@$}\\-])(\.{1,2}\/(?:[\w.@-]+\/)*)$/.exec(before)?.[1] ??
		// The target of a Markdown link needs no dot.
		/\]\(((?:[\w.@-]+\/)*)$/.exec(before)?.[1];
	const own =
		/(?:__dirname|import\.meta\.dirname)\s*,\s*['"]((?:[\w.@-]+\/|[\w.@-]+['"]\s*,\s*['"])*)$/.exec(
			before
		)?.[1];
	const written = chain ?? own?.replace(/['"]\s*,\s*['"]/g, '/');
	if (written === undefined) return null;
	return verdictOf(paths.get(posix.normalize(posix.join(folder, written, name))));
}

/**
 * Whether the text shows that a name is one of a renamed file or folder.
 * @param {string} name
 * @param {{before: string, after: string, folder: string}} place What stands around it, and the
 *   former folder of the file that holds it.
 * @param {ReturnType<typeof createIndex>} index
 * @returns {boolean|null} Null when nothing decides.
 */
function verdict(name, { before, after, folder }, index) {
	const placed = relativeVerdict(before, name, folder, index) ?? rootedVerdict(before, name, index);
	if (placed !== null) return placed;
	const previous = BEFORE.exec(before)?.[1];
	const next = AFTER.exec(after)?.[1];
	const found = [];
	if (previous) found.push(index.pairs.get(`>${folderOf(previous, index.ids)}/${name}`));
	if (next) found.push(index.pairs.get(`<${name}/${next.replace(/\.+$/, '')}`));
	const said = new Set(found.map(verdictOf).filter((one) => one !== null));
	if (said.size === 1) return [...said][0];
	const isFile = index.files.includes(name) && name.includes('.');
	return isFile ? verdictOf(index.names.get(name)) : null;
}

/** The name a match holds, with an extension written as a regular expression does. */
function nameAt(text, start, word) {
	const rest = /^(?:\\+\.\w+)+/.exec(text.slice(start + word.length, start + word.length + AROUND));
	return rest ? word + rest[0].replace(/\\+/g, '') : word;
}

/**
 * Whether a name with holes fits renamed files, and no other.
 * @returns {boolean|null} False when it fits some that keep their hyphen too; null when
 *   it fits no renamed file.
 */
function patternVerdict(match, index) {
	const fixed = match.split(HOLES);
	if (!fixed.some((part) => LETTERS_AND_HYPHEN.test(part))) return null;
	const holes = match.match(HOLES).map((hole) => (/[|?]/.test(hole) ? hole : '.*'));
	const like = new RegExp(
		`^${fixed.map((part, at) => escaped(part.replace(/\\+/g, '')) + (holes[at] ?? '')).join('')}$`
	);
	const said = index.files
		.filter((name) => like.test(name))
		.map((name) => verdictOf(index.names.get(name)));
	return said.includes(true) ? said.every(Boolean) : null;
}

/** A name with holes, with underscores where its text and its holes say a hyphen. */
function underscoredPattern(match) {
	const holes = match.match(HOLES).map((hole) => hole.replace(/^(\[[a-z0-9-]*)-\]/, '$1_]'));
	return match
		.split(HOLES)
		.map((part, at) => underscored(part) + (holes[at] ?? ''))
		.join('');
}

/** The same without the letter of an escape before it: `\btest-`, `\nrun-`. */
const withoutEscape = (text, offset, word) =>
	text[offset - 1] === '\\' && /^[bnrt]/.test(word) ? word.slice(1) : null;

/**
 * Renames the names with holes.
 * @returns {string}
 */
function renamePatterns(text, index, tell) {
	return text.replace(PATTERN, (match, offset) => {
		if (!match.includes('-') || match.search(HOLES) === -1) return match;
		if (FOREIGN.test(text.slice(Math.max(0, offset - AROUND), offset))) return match;
		const said = patternVerdict(match, index);
		const inner = said === null ? withoutEscape(text, offset, match) : null;
		if (inner && patternVerdict(inner, index)) return match[0] + underscoredPattern(inner);
		const folder = said === null ? match.match(OPTIONAL_FOLDER)?.[0] : null;
		if (folder) return folder + renamePatterns(match.slice(folder.length), index, tell);
		if (said === false) tell('pattern', match, offset);
		return said ? underscoredPattern(match) : match;
	});
}

// The actions of GitHub itself, whose owner is called « actions » as our folder is.
const THEIR_ACTION =
	/^(?:(?:up|down)load|setup|configure|deploy|attest|create-github)-|^github-script$/;
const ACTIONS_OWNER = /(?<!\.github\\{0,2}\/|\}\/|[\w.-])actions\\{0,2}\/$/;

/** Whether a name is another project's: an address, a package, an action at a version, a script. */
const isForeign = (name, before, after) =>
	FOREIGN.test(before) ||
	(ACTIONS_OWNER.test(before) && THEIR_ACTION.test(name)) ||
	/[@#]$/.test(before) ||
	/[\w-]:$/.test(before) ||
	/^@\w/.test(after);
const isString = (before, after) => /['"`]\/?$/.test(before) && /^['"`]/.test(after);

/** The start of the names only our programs have. */
const PROGRAM = /^(?:test|codegen)-/;

/** Whether a name is renamed at one place; null when it is only a word there. */
function decide(name, place, index, isNamer) {
	const { before, after } = place;
	const isQuoted = isString(before, after);
	// The first column of a list, as the live checks print theirs.
	const isListed = /(?:^|\n)$/.test(before) && /^ {2}/.test(after);
	if (!place.isShipped && index.strings.has(name) && (isQuoted || isListed)) return true;
	if (!index.names.has(name)) return false;
	const said = verdict(name, place, index);
	if (said !== null) return said;
	if (!index.names.get(name).renamed) return false;
	if (isQuoted && !index.names.get(name).kept && JOINED.test(before)) return true;
	return isQuoted && (isNamer || PROGRAM.test(name)) ? true : null;
}

/** Tells of a word that may have been a name. */
function tellWord(name, { before, after, offset }, tell) {
	if (BEFORE.test(before) || AFTER.test(after)) tell('path', name, offset);
	else if (isString(before, after)) tell('quoted', name, offset);
}

/** A name as a Lua pattern writes it, each hyphen escaped: `user%-list%.json`. */
const LUA_NAME = /\w+(?:%-\w+)+(?:%\.\w+)*/g;
/** The text such a pattern looks for: neither the escapes nor the anchor at its end. */
const withoutLuaEscapes = (text) => text.replace(/%(?=\W)|\$(?=["'])/g, '');

/** Renames the names Lua patterns hold, by the same evidence as the others. */
function renameLuaNames(text, folder, index, isNamer) {
	return text.replace(LUA_NAME, (match, offset) => {
		const name = withoutLuaEscapes(match);
		const end = offset + match.length;
		const before = withoutLuaEscapes(text.slice(Math.max(0, offset - AROUND), offset));
		const after = withoutLuaEscapes(text.slice(end, end + AROUND));
		if (!index.names.has(name) || isForeign(name, before, after)) return match;
		const isRenamed = decide(name, { before, after, folder }, index, isNamer);
		return isRenamed ? match.replaceAll('%-', '_') : match;
	});
}

/**
 * A text with the renamed names it holds.
 * @param {string} text
 * @param {string} file The former path of the file that holds it.
 * @param {ReturnType<typeof createIndex>} index
 * @param {{isNamer?: boolean, isShipped?: boolean, tell?: (kind: string, name: string, offset: number) => void}} [how]
 *   Whether a whole string of this file that spells such a name is one, whether this file is in
 *   an application, where the id of a check is only a word, and who is told of what nothing
 *   decides.
 * @returns {string}
 */
function renameIn(text, file, index, { isNamer = false, isShipped = false, tell = () => {} } = {}) {
	const folder = posix.dirname(file);
	const isKnown = (name) => index.names.has(name) || index.strings.has(name);
	const rename = (word, offset) => {
		const name = nameAt(text, offset, word);
		if (!isKnown(name)) {
			const inner = withoutEscape(text, offset, word);
			return inner ? word[0] + rename(inner, offset + 1) : word;
		}
		const before = text.slice(Math.max(0, offset - AROUND), offset);
		const after = text.slice(offset + word.length, offset + word.length + AROUND);
		if (isForeign(name, before, after)) return word;
		const said = decide(name, { before, after, folder, isShipped }, index, isNamer);
		if (said === null) tellWord(name, { before, after, offset }, tell);
		return said ? underscored(word) : word;
	};
	const words = text.replace(WORD, rename);
	return renamePatterns(renameLuaNames(words, folder, index, isNamer), index, tell);
}

// How a list of tests gives the start of their file names: `/^edit-history-/`, `'bug-csv-'`,
// and a file made up to match one of them.
const PREFIXES = /\/\^[^\s/]+\/|'[a-z]+(?:-[a-z]+)*-'|\b[a-z]+(?:-[a-z]+)+\.test\.cjs\b/g;

/** A text whose lists of prefixes follow the test files they choose. */
const renamePrefixes = (text) => text.replace(PREFIXES, underscored);

module.exports = { createIndex, renameIn, renamePrefixes };
