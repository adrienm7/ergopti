// tools/lib/product-rewrite.cjs

/**
 * ==============================================================================
 * MODULE: Product Name Rewriting
 * DESCRIPTION:
 * What a product rename changes in a text or a path, and what it must leave:
 * the replaced names become the new ones, while the repository folders that
 * keep their name, and the path ids and variables made from them, stay.
 *
 * FEATURES & RATIONALE:
 * 1. A rename moves no root of manifest/paths.json (move-folder.cjs does that).
 *    The rename used to rewrite the folder in every literal holder all the
 *    same: the CI workflows and the documentation then named folders that did
 *    not exist.
 * 2. A path is read by the same rule as a text, so a file or a site route named
 *    after the product moves exactly where the texts now say it is.
 * 3. Pure: the names and the path ids are handed in.
 * ==============================================================================
 */

'use strict';

const { camelName, upperName } = require('./path-literals/names.cjs');

const esc = (value) => value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const any = (values) => `(?:${[...new Set(values)].map(esc).join('|')})`;

/** How a source writes the step between two folders: a/b, a\b, 'a', 'b', one escaped in a string or a class of a pattern. */
const STEP = String.raw`(?:\\{0,2}\/|\\{1,4}|\[[\\/]+\]|(['"\x60]),\s*['"\x60])`;
/** The calls and tables that take a path id, in each language. */
const LOOKUP = String.raw`(?:\b(?:rel|[aA]bs|repo(?:Rel|Abs))\(\s*|\b[iI]ds\[|\bcurrentPath\(\w+, )`;
/** The start of a name: no letter before it, but the one of an escape (\n, \b) is none. */
const START = String.raw`(?:(?<![A-Za-z])|(?<=\\[bBdDnrsStwW]))`;
/** The end of a name: a lowercase letter after it makes a longer word. */
const END = '(?![a-z])';

/**
 * The spellings a rename leaves alone, as one pattern: a root folder named after
 * the product, from its parent or down to what it holds, its ids and variables.
 * @param {Record<string, string>} ids The path ids of manifest/paths.json, resolved.
 * @param {string[]} names The replaced names.
 * @returns {string|null} Null when no root carries one.
 */
function keptPattern(ids, names) {
	const patterns = [];
	for (const [id, folder] of Object.entries(ids)) {
		if (id.includes('.') || !names.includes(folder.split('/').at(-1))) continue;
		const name = esc(folder.split('/').at(-1));
		const parent = folder.split('/').at(-2);
		const within = Object.entries(ids).filter(([other]) => other.startsWith(`${id}.`));
		const children = within.map(([, path]) => path.slice(folder.length + 1).split('/')[0]);
		const parts = within.map(([other]) => other.slice(id.length + 1));
		if (parent) patterns.push(`(?<![A-Za-z])${esc(parent)}${STEP}${name}${END}`);
		if (children.length) patterns.push(`(?<![\\w-])${name}(?=${STEP}${any(children)}\\b)`);
		// An id is also built: `x.${os}`, 'x.' + os.
		if (parts.length)
			patterns.push(`(?<![\\w./-])${esc(id)}(?=\\\\?\\.(?:${any(parts)}\\b|\\$\\{|['"\x60(]))`);
		patterns.push(`\\{${esc(id)}(?=\\})`, `${LOOKUP}['"\x60]${esc(id)}(?=['"\x60])`);
		// « the `x` id », as the documentation says it.
		patterns.push(`\x60${esc(id)}(?=\x60\\s+id\\b)`);
		patterns.push(`\\bP_${esc(id.toUpperCase())}${END}`);
		// The constants of Swift and Java: `RepoPaths.xMacos`, `RepoPaths.X_MACOS`.
		patterns.push(`\\bRepoPaths\\.(?:${esc(camelName(id))}|${esc(upperName(id))})${END}`);
	}
	return patterns.length ? patterns.join('|') : null;
}

/**
 * Builds the rewriter of a rename. A hit is a replaced name not glued to a
 * letter before it nor to a lowercase letter after it, as the product-name
 * ratchet counts it.
 * @param {{from: string, to: string}[]} pairs The replaced names, longest first.
 * @param {Record<string, string>} ids The resolved path ids.
 * @returns {(text: string) => string}
 */
function rewriter(pairs, ids) {
	if (!pairs.length) return (text) => text;
	const to = new Map(pairs.map((pair) => [pair.from, pair.to]));
	const names = [...to.keys()];
	const kept = keptPattern(ids, names);
	const hit = `${START}(?<name>${any(names)})${END}`;
	const pattern = new RegExp(kept ? `${kept}|${hit}` : hit, 'g');
	return (text) => text.replace(pattern, (found, ...rest) => to.get(rest.at(-1).name) ?? found);
}

module.exports = { rewriter };
