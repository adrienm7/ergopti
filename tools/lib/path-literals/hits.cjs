// tools/lib/path-literals/hits.cjs

/**
 * ==============================================================================
 * MODULE: Repository Path Literal Finder
 * DESCRIPTION:
 * Finds every literal spelling of a repository path in a text, with its place:
 *   slash      <root>/<folder>, ./<root>/<folder>
 *   backslash  <root>\<folder>
 *   piecewise  '<root>', '<folder>'  or  ROOT, '<root>'
 *   hop        a ../ chain, a '..' argument run, parents[N] or nested dirname
 *              that climbs above the root folder holding the file
 *   rooted     a slash path after the repository's own folder, as a variable or
 *              a joined text writes it, or a folder before a Lua search pattern
 *              (?.lua); only when the caller asks for them
 *   escaped    <root>\/<folder>, as a regular expression spells it; with the rooted ones
 * The path ratchet counts these hits and the codemod replaces them, so what one
 * refuses is exactly what the other rewrites. A caller that asks about some
 * roots only (the rename drill) goes without the rooted ones.
 *
 * FEATURES & RATIONALE:
 * 1. No lookbehind in the patterns: V8 scans a literal-led alternation quickly
 *    and checks the character before each hit in JS (a lookbehind-led pattern
 *    made one full scan take fourteen minutes).
 * 2. Two structurally required lines are not hits: a file's first-line header
 *    naming its own path (after a shebang), which the convention lint demands,
 *    and a workflow or action step's `uses: ./…`, which GitHub reads only as a
 *    literal path.
 * 3. A folder the repository no longer has and whose name is one common word (src,
 *    static) is a path only after the repository's own folder: elsewhere it is the
 *    folder of an older release, of another project or of a package.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const repoPaths = require('../repo-paths.cjs');

/**
 * One literal spelling of a path.
 * @typedef {object} Hit
 * @property {'slash'|'backslash'|'piecewise'|'hop'|'rooted'|'escaped'} kind How it is spelled.
 * @property {number} index Where it starts in the text.
 * @property {string} match The matched text.
 */

/** Escapes a literal for a regular expression. */
const esc = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

/** A comment line that names the file itself, as the convention lint's header does. */
const HEADER = /^\s*(?:#|\/\/|---?|;|<!--|\/\*)\s*(\S+?)\s*(?:-->|\*\/)?\s*$/;
/** A step's local action or reusable workflow, which GitHub reads only as a literal. */
const LOCAL_USES = /^\s*(?:-\s+)?uses:\s*['"]?\.\/\S+?['"]?\s*$/;
/** What must stand on the first line, before the header: a shebang, or the version of the Swift tools. */
const REQUIRED_FIRST = /^(#!|\/\/ swift-tools-version:)/;

/** The same text with a line emptied by spaces, so every offset stays. */
const blank = (line) => ' '.repeat(line.length);

/**
 * Blanks the structurally required path lines. Blanking keeps every offset.
 * @param {string} rel Repository-relative path of the file.
 * @param {string} text File text.
 * @returns {string}
 */
function blankRequiredLines(rel, text) {
	const lines = text.split('\n');
	const first = REQUIRED_FIRST.test(lines[0] ?? '') ? 1 : 0;
	const header = HEADER.exec(lines[first] ?? '');
	if (header && header[1] === rel) lines[first] = blank(lines[first]);
	if (rel.startsWith(`${repoPaths.ids.github}/`) && /\.ya?ml$/.test(rel))
		for (let i = 0; i < lines.length; i++)
			if (LOCAL_USES.test(lines[i])) lines[i] = blank(lines[i]);
	return lines.join('\n');
}

/** A pattern that matches none of an empty list. */
const alternatives = (values, spell) => values.map(spell).join('|') || '(?!)';

/** The patterns of the path values, the longest first; `wildcards` may start what follows a folder. */
function valuePatterns(values, wildcards) {
	const sorted = [...new Set(values)].sort((a, b) => b.length - a.length);
	const multi = sorted.filter((v) => v.includes('/'));
	const single = sorted.filter((v) => !v.includes('/'));
	// A folder may also end in a slash, before a quote, or before a group of a pattern.
	const tail = String.raw`(?=[/\\](?:[\w.*{$([${wildcards}-]|['"\x60\s,;)\]}:|^]|$)|['"\x60\s,;)\]}:]|$)`;
	// A one-segment root (tools, docs) is a path only when a segment follows it.
	const sep = String.raw`(?=[/\\][\w.*{$${wildcards}-]|/[([|'"\x60])`;
	const segments = (spell, joint) => (v) => v.split('/').map(spell).join(joint);
	const quoted = (segment) => `['"]${esc(segment)}['"]`;
	const folder = 'REPO_ROOT|ROOT|ROOT_DIR|repoRoot|repo_root|REPO|rootDir|root';
	// A regular expression escapes the slash, and may escape a leading dot.
	const slash = String.raw`\\/`;
	const inRegex = (segment) => esc(segment).replaceAll('\\.', String.raw`\\?\.`);
	const source = {
		escaped: `(?:${alternatives(multi, segments(inRegex, slash))})(?=\\\\/|[^\\w-]|$)|(?:${alternatives(single, inRegex)})(?=${slash}[\\w.*{$(\\[\\\\-])`,
		slashAll: `(?:${alternatives(multi, esc)})${tail}|(?:${alternatives(single, esc)})${sep}`,
		slashMulti: `(?:${alternatives(multi, esc)})${tail}`,
		back: String.raw`(?:${alternatives(multi, segments(esc, String.raw`\\{1,2}`))})(?=\\)`,
		piece: alternatives(multi, segments(quoted, String.raw`\s*[,/]\s*`)),
		pieceSingle: String.raw`\b(?:${folder})\s*(?:,|/)\s*['"](?:${alternatives(single, esc)})['"]`
	};
	return Object.fromEntries(Object.entries(source).map(([k, v]) => [k, new RegExp(v, 'gm')]));
}

const WORD = /[\w@$.\-/\\]/;

/** A path starts at a boundary, or after "./" (but not "../", which is a hop). */
function leads(text, i) {
	if (i === 0 || !WORD.test(text[i - 1])) return true;
	const slash = text[i - 1] === '/' || text[i - 1] === '\\';
	return slash && text[i - 2] === '.' && (i < 3 || !/[.\w]/.test(text[i - 3]));
}

/** In a regular expression a path starts after anything but a word or another folder. */
const escapedLeads = (text, i) => i === 0 || !/[\w@$\-/]/.test(text[i - 1]);

/** What names the folder of the repository before a one-segment root. */
const ROOT_NAME = /(?:root|repo\w*|repository|workspace|checkout|src)\}?$/i;
/** What already comes from the manifest: the path after it is inside that folder. */
const FROM_MANIFEST = /(?:P_[A-Z0-9_]+\s*\}?|\)|Path)\}$/;

/** A path after "/" whose other side is a variable, or the edge of a joined text. */
function followsRoot(text, m) {
	if (text[m.index - 1] !== '/') return false;
	const before = text.slice(Math.max(0, m.index - 80), m.index - 1);
	const several = m[0].includes('/');
	if (/['"`]$/.test(before)) return several;
	const variable = /\$(?:env:)?\w+$/.test(before) || /\$\{[^{}]*\}$/.test(before);
	if (!variable || FROM_MANIFEST.test(before) || /\$\{?P_\w+$/.test(before)) return false;
	return several || ROOT_NAME.test(before);
}

/** Each spelling of a climb, with the levels one match climbs. */
const HOPS = [
	{
		pattern: /(?:\.\.[/\\])+/g,
		levels: (m) => m[0].length / 3,
		starts: (text, i) => i === 0 || !/[\w.]/.test(text[i - 1])
	},
	{
		pattern: /(?:(['"])\.\.\1\s*,\s*)*(['"])\.\.\2/g,
		levels: (m) => (m[0].match(/\.\./g) || []).length
	},
	{ pattern: /\.parents\[(\d+)\]/g, levels: (m) => Number(m[1]) },
	{
		pattern: /(?:(?:path\.|os\.path\.)?dirname\(\s*){2,}(?:__dirname|__file__)/g,
		levels: (m) => (m[0].match(/dirname\(/g) || []).length - (m[0].endsWith('__file__') ? 1 : 0)
	}
];

/** One hit of a match. */
const hit = (kind, m) => ({ kind, index: m.index, match: m[0] });

/** The hits of one pattern, those a test accepts. */
const hitsOf = (kind, text, pattern, accepts = () => true) =>
	[...text.matchAll(pattern)].filter(accepts).map((m) => hit(kind, m));

/** The climbs that leave the root folder of a file `depth` folders below it. */
const hopsOf = (text, depth) =>
	HOPS.flatMap(({ pattern, levels, starts = () => true }) =>
		hitsOf('hop', text, pattern, (m) => levels(m) > depth && starts(text, m.index))
	);

/**
 * Builds the finder for a set of path values and product roots.
 * @param {string[]} values Every root, anchor and former path, POSIX.
 * @param {string[]} roots The root folders that bound a hop, POSIX.
 * @param {string[]} independent Folders with their own module roots (packages).
 * @param {{rooted?: boolean, former?: string[]}} [options] Whether to find the rooted
 *   paths too, and the folders the repository no longer has.
 * @returns {(rel: string, text: string) => Hit[]} The hits, in the order of the text.
 */
function makeFinder(values, roots, independent, { rooted = false, former = [] } = {}) {
	const patterns = valuePatterns(values, rooted ? '?' : '');
	const rootsByLength = [...roots].sort((a, b) => b.length - a.length);

	/** How many folders separate a file from the root folder that holds it. */
	const depthOf = (rel) => {
		const root = rootsByLength.find((r) => rel.startsWith(`${r}/`)) || '';
		return path.posix
			.dirname(rel)
			.slice(root.length)
			.split('/')
			.filter((s) => s && s !== '.').length;
	};

	const gone = new Set(former.filter((folder) => !folder.includes('/')));

	/** The slash paths, and the rooted ones when they are asked for. */
	const slashes = (text, pattern) =>
		[...text.matchAll(pattern)].flatMap((m) => {
			if (leads(text, m.index)) return gone.has(m[0]) ? [] : [hit('slash', m)];
			return rooted && followsRoot(text, m) ? [hit('rooted', m)] : [];
		});

	/** The paths a regular expression spells, but not a folder below another one. */
	const escapes = (text) =>
		text.includes(String.raw`\/`)
			? hitsOf('escaped', text, patterns.escaped, (m) => {
					if (m[0].includes('/') || !gone.has(m[0])) return escapedLeads(text, m.index);
					return false;
				})
			: [];

	return (rel, raw) => {
		const text = blankRequiredLines(rel, raw);
		const inIndependent = independent.some((p) => rel.startsWith(`${p}/`));
		const found = [
			...slashes(text, inIndependent ? patterns.slashMulti : patterns.slashAll),
			...hitsOf('backslash', text, patterns.back, (m) => leads(text, m.index)),
			...hitsOf('piecewise', text, patterns.piece),
			...(inIndependent
				? []
				: hitsOf('piecewise', text.replace(patterns.piece, blank), patterns.pieceSingle)),
			...(rooted ? escapes(text) : []),
			...hopsOf(text, depthOf(rel))
		];
		return found.sort((a, b) => a.index - b.index);
	};
}

/**
 * Counts the hits of each kind.
 * @param {Hit[]} hits The hits of one file.
 * @returns {Record<string, number>} Kind to count, without the kinds not found.
 */
function tally(hits) {
	const counts = {};
	for (const { kind } of hits) counts[kind] = (counts[kind] || 0) + 1;
	return counts;
}

/** Whether a hit spells its folder as the manifest does, with slashes. */
const isWritten = ({ kind }) => kind === 'slash' || kind === 'rooted';

/**
 * Every path value a manifest defines or used to define.
 * @param {{former: Record<string, string|string[]>}} manifest The paths manifest.
 * @param {Record<string, string>} ids Its resolved ids.
 * @returns {string[]}
 */
function manifestValues(manifest, ids) {
	return [...Object.values(ids), ...Object.values(manifest.former).flat()];
}

/**
 * The folders a manifest used to define and that no id names today.
 * @param {{former: Record<string, string|string[]>}} manifest The paths manifest.
 * @param {Record<string, string>} ids Its resolved ids.
 * @returns {string[]}
 */
function formerFolders(manifest, ids) {
	const current = new Set(Object.values(ids));
	return Object.values(manifest.former)
		.flat()
		.filter((folder) => !current.has(folder));
}

module.exports = { formerFolders, isWritten, makeFinder, manifestValues, tally };
