// tools/lib/modules/rename-rules.cjs

/**
 * ==============================================================================
 * MODULE: Rules Of A Folder Rename
 * DESCRIPTION:
 * What a move file of rename-folder.cjs decides for each occurrence of the old
 * name: renamed, kept by a rule, or left because it is a code identifier.
 *
 * FEATURES & RATIONALE:
 * 1. Token by token: one line can name the checkout and an installed package.
 * 2. Pure: a move file and a text in, the new text and the decisions out, so the
 *    test runs the rules on planted text.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const repoPaths = require('#paths');
const { globToRegExp } = require('../quality/literal-ratchet.cjs');
const { classifyToken } = require('../text/name-tokens.cjs');

/**
 * The keep modes of a file that describes an installed package: a
 * `package-tree` file (a builder, an updater) renames only the checkout path;
 * a `package-tests` file, a test that stages a package beside the checkout it
 * reads, also renames the tree it reaches as the sibling of a driver root.
 */
const PACKAGE_MODES = new Set(['package-tree', 'package-tests']);
/** A file whose every line keeps the old name: the rules of a move that is over. */
const AS_WRITTEN = 'as-written';

/**
 * Expands the `{id}` templates of a path with the ids of a manifest.
 * @param {Record<string, string>} ids
 * @param {string} template
 * @returns {string}
 */
function expandWith(ids, template) {
	return template.replace(/\{([\w.]+)\}/g, (_, id) => {
		if (!Object.hasOwn(ids, id)) throw new Error(`unknown path id "${id}"`);
		return ids[id];
	});
}

/**
 * Checks and compiles one keep rule; its file glob may use path templates.
 * @param {object} rule
 * @param {Record<string, string>} ids
 * @returns {object}
 */
function compileKeep(rule, ids) {
	const mode = rule.mode || 'line';
	const known = PACKAGE_MODES.has(mode) || mode === AS_WRITTEN || (mode === 'line' && rule.line);
	if (!rule.file || !rule.reason || !known)
		throw new Error(
			`keep rule without file, reason, a known mode or its line: ${JSON.stringify(rule)}`
		);
	return {
		file: globToRegExp(expandWith(ids, rule.file)),
		glob: rule.file,
		mode,
		line: mode === 'line' ? new RegExp(rule.line) : null,
		pattern: mode === 'line' ? rule.line : `(${mode})`,
		reason: rule.reason,
		hits: 0
	};
}

/**
 * The context of one move on one checkout: its names, token and rules.
 * @param {object} data A move file's content.
 * @param {{root: string, manifest: object}} at The checkout and its manifest.
 * @returns {object}
 */
function moveContext(data, { root, manifest }) {
	if (data.applied) throw new Error(`${data.anchor} was renamed by ${data.applied} already.`);
	const ids = repoPaths.resolveIds(manifest);
	const template = manifest.anchors[data.anchor] ?? manifest.roots[data.anchor];
	if (!template) throw new Error(`${data.anchor} is no path id of the manifest.`);
	const oldName = path.posix.basename(template);
	if (!/^[\w.-]+$/.test(data.to || '')) throw new Error(`bad target name: ${data.to}`);
	const escaped = oldName.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
	return {
		root,
		manifest,
		ids,
		anchor: data.anchor,
		oldName,
		newName: data.to,
		token: new RegExp(`(?<![A-Za-z0-9_$])${escaped}(?![A-Za-z0-9_])`, 'g'),
		checkoutPrefix: `${path.posix.basename(path.posix.dirname(template))}/`,
		keeps: (data.keep || []).map((rule) => compileKeep(rule, ids)),
		installed: (data.installed || []).map((pattern) => ({
			glob: '**',
			before: new RegExp(pattern),
			pattern,
			hits: 0
		})),
		builds: (data.builds || []).map((t) => expandWith(ids, t)),
		describing: new Set((data.describes || []).map((t) => expandWith(ids, t))),
		receipts: (data.receipts || []).map((t) => expandWith(ids, t))
	};
}

/**
 * Whether the text before a token makes it the tree of an installed package,
 * whatever file names it: one line can name the checkout and the package.
 * @param {object} move
 * @param {string} before
 * @returns {boolean}
 */
function installedPath(move, before) {
	const rule = move.installed.find((k) => k.before.test(before));
	if (rule) rule.hits++;
	return Boolean(rule);
}

/**
 * Whether the text before a token makes it the checkout's folder.
 * @param {object} move
 * @param {string} before
 * @param {string} mode
 * @returns {boolean}
 */
function checkoutPath(move, before, mode) {
	if (before.endsWith(move.checkoutPrefix) || /appPath\(\s*['"]$/.test(before)) return true;
	// A sibling of a driver root is the checkout's tree, or a planted package
	// whose resolvers accept either name beside the driver.
	return (
		mode === 'package-tests' &&
		/(?:\.\.[/\\]|\.\.['"],\s*['"]|\b(?:DRIVER|driver|source|root)\.parent\s*\/\s*['"])$/.test(
			before
		)
	);
}

/**
 * Rewrites the tokens of one line.
 * @param {object} move
 * @param {string} line
 * @param {{ext: string, tree: object|undefined, renamed: object, kept: object[], number: number}} ctx
 * @returns {string}
 */
function rewriteLine(move, line, ctx) {
	return line.replace(move.token, (match, index) => {
		if (installedPath(move, line.slice(0, index))) return match;
		if (ctx.tree && !checkoutPath(move, line.slice(0, index), ctx.tree.mode)) {
			ctx.tree.hits++;
			return match;
		}
		const kind = classifyToken(line, index, move.oldName.length, ctx.ext);
		if (kind === 'identifier') {
			ctx.kept.push({ line: ctx.number, kind, text: line.trim().slice(0, 160) });
			return match;
		}
		ctx.renamed[kind] = (ctx.renamed[kind] || 0) + 1;
		return move.newName;
	});
}

/**
 * Rewrites one text, returning the new text and what it decided.
 * @param {object} move
 * @param {string} rel Repository-relative path.
 * @param {string} text
 * @returns {{text: string, renamed: Record<string, number>, kept: object[]}}
 */
function rewriteText(move, rel, text) {
	const mine = move.keeps.filter((k) => k.file.test(rel));
	const whole = mine.find((k) => k.mode === AS_WRITTEN);
	if (whole) {
		whole.hits += [...text.matchAll(move.token)].length;
		return { text, renamed: {}, kept: [] };
	}
	const ctx = {
		ext: path.posix.extname(rel).toLowerCase(),
		tree: mine.find((k) => PACKAGE_MODES.has(k.mode)),
		renamed: {},
		kept: [],
		number: 0
	};
	const lineKeeps = mine.filter((k) => k.mode === 'line');
	const lines = text.split('\n').map((line, n) => {
		if (!line.includes(move.oldName)) return line;
		const keep = lineKeeps.find((k) => k.line.test(line));
		if (keep) {
			keep.hits++;
			return line;
		}
		ctx.number = n + 1;
		return rewriteLine(move, line, ctx);
	});
	return { text: lines.join('\n'), renamed: ctx.renamed, kept: ctx.kept };
}

module.exports = { expandWith, moveContext, rewriteText };
