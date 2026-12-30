// tools/build/compact-bundle-sources.cjs

/**
 * ==============================================================================
 * MODULE: Bundle Source Compactor
 * DESCRIPTION:
 * Removes the comments of the scripts, styles and TOML data the packages of the
 * three computers ship. They weighed 0.5 to 0.8 MB of each download once compressed,
 * and no driver code nor page reads them. The Lua goes through the Lua payload
 * compactor, which the macOS and Linux packages run on their whole trees.
 *
 * FEATURES & RATIONALE:
 * 1. Every line keeps its number: a comment leaves its line breaks behind, so an
 *    error and a field report name the line of the repository source.
 * 2. Real parsers find the comments (Babel, PostCSS), so a string, a template or a
 *    regular expression that looks like one is never touched. A TOML comment goes
 *    only when it holds a whole line, and the document must still parse to the
 *    same values.
 * 3. A comment that states a copyright or a licence stays, with the lines around it:
 *    the notices ship with what they cover.
 * 4. Fail fast: a file that does not parse stops the build.
 * 5. One rule says which files, for the three: the « compact » entry of the Windows
 *    bundle manifest, over the paths of the repository.
 * 6. A locale file loses the texts only other systems read (bundle-texts.json).
 *
 * USAGE: node compact-bundle-sources.cjs <linux|macos|windows> < paths.json > contents.json
 *   A JSON list of absolute paths in, an object path -> compacted text out.
 *        node compact-bundle-sources.cjs <linux|macos> --tree <staged folder> <its folder in the repository>
 *   Compacts in place the files of a staged copy that the rule names.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { isDeepStrictEqual } = require('node:util');
const { compileExclusionGroups, exclusionFor } = require('../lib/host/payload-exclusions.cjs');
const { compactLua, refuseTrackedTree } = require('./compact-lua-payload.cjs');

const SYSTEMS = Object.freeze(['linux', 'macos', 'windows']);
const NOTICE = /copyright|licen[cs]e|spdx|©/i;

/**
 * Removes ranges of a text, but for their line breaks.
 * @param {string} source The text.
 * @param {{start: number, end: number}[]} ranges What goes, in order.
 * @returns {string} The rest.
 */
function without(source, ranges) {
	const parts = [];
	let position = 0;
	for (const { start, end } of ranges) {
		// One space keeps two tokens apart where the comment was their only separation.
		const breaks = source.slice(start, end).replace(/[^\n]+/g, '') || ' ';
		parts.push(source.slice(position, start), breaks);
		position = end;
	}
	parts.push(source.slice(position));
	return parts.join('');
}

/**
 * The comments that may go: a notice stays, with the line comments that touch it.
 * @param {string} source The text.
 * @param {{start: number, end: number}[]} comments Every comment, in order.
 * @returns {{start: number, end: number}[]} The ranges to remove.
 */
function removable(source, comments) {
	const blocks = [];
	for (const comment of comments) {
		const block = blocks.at(-1);
		const between = block ? source.slice(block.at(-1).end, comment.start) : null;
		if (between !== null && /^[ \t]*\n[ \t]*$/.test(between)) block.push(comment);
		else blocks.push([comment]);
	}
	return blocks
		.filter((block) => !NOTICE.test(source.slice(block[0].start, block.at(-1).end)))
		.flat();
}

/** @param {string} source A script or a module. @returns {string} It without its comments. */
function compactScript(source) {
	const { parse } = require('@babel/parser');
	const { comments } = parse(source, { sourceType: 'unambiguous' });
	return without(source, removable(source, comments));
}

/** @param {string} source A style sheet. @returns {string} It without its comments. */
function compactStyle(source) {
	const comments = [];
	require('postcss')
		.parse(source)
		.walkComments(({ source: { start, end } }) => {
			comments.push({ start: start.offset, end: end.offset });
		});
	return without(source, removable(source, comments));
}

/** @param {string} source A TOML document. @returns {string} It without its comment lines. */
function compactToml(source) {
	const { parse } = require('smol-toml');
	const comments = [...source.matchAll(/^[ \t]*#.*$/gm)].map((match) => ({
		start: match.index,
		end: match.index + match[0].length
	}));
	const compacted = without(source, removable(source, comments));
	if (!isDeepStrictEqual(parse(source), parse(compacted)))
		throw new Error('a line of a multi-line string looks like a comment');
	return compacted;
}

/**
 * @param {string} key A text's key.
 * @param {string} system The system whose package is built.
 * @returns {boolean} Whether that package leaves the text out.
 */
function leftOut(key, system) {
	return require('./bundle-texts.json').families.some(
		({ prefix, left_out_of: systems, keep = [] }) =>
			key.startsWith(prefix) &&
			systems.includes(system) &&
			!keep.some((kept) => key.startsWith(kept))
	);
}

/**
 * @param {string} source A locale file.
 * @param {string} system The system whose package is built.
 * @returns {string} It without the texts only other systems read.
 */
function compactLocale(source, system) {
	const texts = Object.entries(JSON.parse(source)).filter(([key]) => !leftOut(key, system));
	return JSON.stringify(Object.fromEntries(texts), null, '\t') + '\n';
}

const COMPACTORS = Object.freeze({
	'.css': compactStyle,
	'.js': compactScript,
	'.json': compactLocale,
	'.lua': compactLua,
	'.toml': compactToml
});

/**
 * Compacts one source by its extension.
 * @param {string} file Its path or name, for the extension and the messages.
 * @param {string} source Its text.
 * @param {string} system The system whose package is built.
 * @returns {string} The compacted text.
 */
function compactSource(file, source, system) {
	if (!SYSTEMS.includes(system)) throw new Error(`unknown system: ${system}`);
	const compactor = COMPACTORS[path.extname(file)];
	if (!compactor) throw new Error(`${file}: no compactor for this extension`);
	try {
		return compactor(source, system);
	} catch (error) {
		throw new Error(`${file}: ${error.message}`, { cause: error });
	}
}

/** @returns {(target: string) => boolean} Whether a repository path ships without its comments. */
function shippedRule() {
	const { globs, except, why } = require('./windows_bundle_manifest.json').compact;
	const groups = compileExclusionGroups([
		{ group: 'compact', reason: why, patterns: globs, except }
	]);
	return (target) => exclusionFor(groups, target) !== null;
}

/**
 * Compacts in place the files of a staged tree that the rule names.
 * @param {string} root The staged folder.
 * @param {string} source The repository path the folder is a copy of.
 * @param {string} system The system whose package is built.
 * @returns {{files: number, before: number, after: number}} What it did.
 */
function compactTree(root, source, system) {
	const named = shippedRule();
	const total = { files: 0, before: 0, after: 0 };
	for (const entry of fs.readdirSync(root, { recursive: true, withFileTypes: true })) {
		const file = path.join(entry.parentPath, entry.name);
		const relative = path.relative(root, file).split(path.sep).join('/');
		if (!entry.isFile() || !named(`${source}/${relative}`)) continue;
		const text = fs.readFileSync(file, 'utf8');
		const compacted = compactSource(file, text, system);
		const { atime, mtime } = fs.statSync(file);
		fs.writeFileSync(file, compacted);
		fs.utimesSync(file, atime, mtime);
		total.files += 1;
		total.before += Buffer.byteLength(text);
		total.after += Buffer.byteLength(compacted);
	}
	if (total.files === 0) throw new Error(`the compact rule names no file of ${root}`);
	return total;
}

if (require.main === module && process.argv[3] === '--tree') {
	const [system, , root, source, ...rest] = process.argv.slice(2);
	if (!root || !source || rest.length > 0) {
		console.error(
			'Usage: compact-bundle-sources.cjs <system> --tree <staged folder> <repository folder>'
		);
		process.exit(2);
	}
	refuseTrackedTree(root);
	const { files, before, after } = compactTree(root, source, system);
	console.log(`[compact-bundle-sources] ${files} files, ${before} -> ${after} bytes`);
} else if (require.main === module) {
	const system = process.argv[2];
	const files = JSON.parse(fs.readFileSync(0, 'utf8'));
	const compacted = files.map((file) => [
		file,
		compactSource(file, fs.readFileSync(file, 'utf8'), system)
	]);
	process.stdout.write(JSON.stringify(Object.fromEntries(compacted)));
}

module.exports = Object.freeze({ compactSource, compactTree, leftOut, SYSTEMS });
