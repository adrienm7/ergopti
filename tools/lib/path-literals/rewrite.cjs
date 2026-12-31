// tools/lib/path-literals/rewrite.cjs

/**
 * ==============================================================================
 * MODULE: Path Literal Rewriter
 * DESCRIPTION:
 * Rewrites the literal repository paths of one file: a comment names the path id
 * in braces, a string or an argument reads the manifest through the reader of
 * its language. What a rule cannot decide stays as written and is returned with
 * its reason.
 *
 * FEATURES & RATIONALE:
 * 1. Pure: a text goes in, a text and the list of what is left come out, so the
 *    same tree always gives the same change and a second run changes nothing.
 * 2. Lines under the folder mover's `move-folder: history` marks keep their
 *    path: they name a past place on purpose.
 * 3. The result is found again: a rewrite that leaves a hit it claimed to remove
 *    throws instead of being written.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const javascript = require('./javascript.cjs');
const { isWritten } = require('./hits.cjs');
const { planData } = require('./data.cjs');
const python = require('./python.cjs');
const workflow = require('./workflow.cjs');
const { BY_EXTENSION, STRING_READERS } = require('./languages.cjs');
const { regionsOf } = require('./lexer.cjs');
const { withLoader, withLuaTable } = require('./loader.cjs');
const { shorten } = require('./rooted.cjs');

/**
 * What the rewriter knows of the repository.
 * @typedef {object} Repository
 * @property {(rel: string, text: string) => object[]} find The path literals of a text.
 * @property {Record<string, string>} ids Each path id and its folder.
 * @property {(rel: string) => boolean} isExpanded Whether the reader of a data file expands ids.
 * @property {(rel: string) => string} specifierOf How a JavaScript file imports the paths
 *   module, or an empty text.
 */

/** A comment a program reads: it needs its path as it is. */
const DIRECTIVE =
	/shellcheck\s+(?:source|disable)|sourceMappingURL|@import|@source|\bimport\(|<reference|eslint-|#Include/;

/** The file shellcheck would follow: once the line below reads a variable, it cannot. */
const SHELLCHECK_SOURCE = /^\s*# shellcheck source=\S+/;
const unfollowed = (text, hit, directive) => {
	const line = text.lastIndexOf('\n', hit.index) + 1;
	const value = directive.indexOf('=') + 1;
	return { start: line + value, end: line + directive.length, text: '/dev/null' };
};

/** The ids and their folders, the deepest first. */
const placesOf = (ids) => Object.entries(ids).sort((a, b) => b[1].length - a[1].length);

/** Path to `{id}/rest`, by the deepest id that holds it. */
function templater(ids) {
	const places = placesOf(ids);
	return (target) => {
		const found = places.find(([, at]) => target === at || target.startsWith(`${at}/`));
		return found ? `{${found[0]}}${target.slice(found[1].length)}` : null;
	};
}

/** The folder a hit spells, whatever its spelling; empty for a climb. */
function folderOf({ kind, match }) {
	if (isWritten({ kind })) return match;
	if (kind === 'backslash') return match.replace(/\\+/g, '/');
	if (kind === 'piecewise')
		return [...match.matchAll(/['"]([^'"]+)['"]/g)].map((m) => m[1]).join('/');
	return '';
}

/** The folder of the action that gives the paths to a job. */
const actionOf = (ids) => `${ids.github}/actions/${workflow.ACTION_NAME}`;

/** Whether a name ends at a place; the period that closes a sentence is not part of it. */
const endsAt = (text, index) => !/^(?:[\w-]|\.\w)/.test(text.slice(index, index + 2));

/** The text a folder has at a place, in the spelling of the hit, or null. */
function spelledAt(hit, text, folder) {
	if (isWritten(hit)) return text.startsWith(folder, hit.index) ? folder : null;
	if (hit.kind !== 'backslash') return null;
	const joint = hit.match.includes('\\\\') ? '\\\\' : '\\';
	const spelled = folder.split('/').join(joint);
	return text.startsWith(spelled, hit.index) ? spelled : null;
}

/** Names the deepest id a path stands on: the finder stops at a folder a file follows. */
function named(hit, text, places) {
	for (const [id, folder] of places) {
		const match = spelledAt(hit, text, folder);
		if (match && endsAt(text, hit.index + match.length)) return { ...hit, id, match };
	}
	return { ...hit, id: places.find(([, folder]) => folder === folderOf(hit))?.[0] };
}

/** Applies edits to a text; two that overlap are a defect of the rules. */
function apply(text, edits) {
	const ordered = [...edits].sort((a, b) => a.start - b.start || a.end - b.end);
	let out = '';
	let at = 0;
	for (const edit of ordered) {
		if (edit.start < at) throw new Error(`two edits overlap at offset ${edit.start}`);
		out += text.slice(at, edit.start) + edit.text;
		at = edit.end;
	}
	return out + text.slice(at);
}

/** The regions of a text; JavaScript gets its comments from its parser. */
function regionsFor(text, language) {
	if (language !== 'javascript') return regionsOf(text, language);
	return javascript
		.parse(text)
		.comments.map(({ start, end }) => ({ type: 'comment', start, end, open: '//' }));
}

/** Plans the comments: the id in braces, or the file itself. */
function planComments(rel, text, hits, regions) {
	const edits = [];
	const left = [];
	for (const hit of hits) {
		const region = regions.find((r) => r.start <= hit.index && hit.index < r.end);
		const lineEnd = `${text}\n`.indexOf('\n', hit.index);
		const line = text.slice(text.lastIndexOf('\n', hit.index) + 1, lineEnd);
		const checked = SHELLCHECK_SOURCE.exec(line);
		if (checked) edits.push(unfollowed(text, hit, checked[0]));
		else if (DIRECTIVE.test(line)) left.push({ hit, reason: 'a comment a program reads' });
		else if (!hit.id)
			left.push({
				hit,
				reason:
					hit.kind === 'hop' ? 'a climb in a comment' : 'a former path, kept on purpose or stale'
			});
		else if (hit.kind === 'piecewise') left.push({ hit, reason: 'folder names in a comment' });
		else {
			const whole = text.startsWith(rel, hit.index) && endsAt(text, hit.index + rel.length);
			const end = hit.index + (whole ? rel.length : hit.match.length);
			if (end > region.end) left.push({ hit, reason: 'a path the comment does not hold whole' });
			else edits.push({ start: hit.index, end, text: whole ? '<this file>' : `{${hit.id}}` });
		}
	}
	return { edits, left, done: edits.length };
}

const UNLOADED = 'the file does not load its path reader before this line';

/** Plans the strings of the languages read by regions. */
function planStrings(rel, text, hits, regions, language) {
	const edits = [];
	const left = [];
	const reader = STRING_READERS[language];
	for (const hit of hits) {
		const region = regions.find((r) => r.start <= hit.index && hit.index < r.end);
		const reason = !hit.id
			? hit.kind === 'hop'
				? 'a climb in code'
				: 'a former path, kept on purpose or stale'
			: !reader
				? `no path reader for a ${language} text`
				: !reader.ready(text, hit.index, rel, region)
					? UNLOADED
					: null;
		const edit = reason ? null : reader.edit(hit, region, text);
		if (edit) edits.push(edit);
		else left.push({ hit, reason: reason ?? 'a string that cannot hold the reader' });
	}
	return { edits, left, done: edits.length };
}

/** How each language with rules of its own plans its code; the others go by their strings. */
const CODE_PLANS = {
	javascript: ({ rel, text }, code, { ids, specifierOf }) =>
		javascript.planCode({ rel, text, specifier: specifierOf(rel) }, code, templater(ids)),
	python: ({ rel, text, regions }, code, { ids }) =>
		python.planCode({ rel, text, toolsRoot: ids.tools }, code, regions),
	yaml: ({ text }, code, { ids }) => workflow.planCode({ text, action: actionOf(ids) }, code)
};

/** Plans the comments and the code of a source. */
function planSource({ rel, text, language, isExpanded }, hits, repository) {
	const regions = regionsFor(text, language);
	const isComment = (hit) =>
		regions.some((r) => r.type === 'comment' && r.start <= hit.index && hit.index < r.end);
	const code = hits.filter((hit) => !isComment(hit));
	const plans = [planComments(rel, text, hits.filter(isComment), regions)];
	if (!code.length) return plans;
	const planCode = CODE_PLANS[language];
	if (planCode) plans.push(planCode({ rel, text, regions }, code, repository));
	else if (isExpanded) plans.push(planData({ text, isExpanded }, code));
	else plans.push(planStrings(rel, text, code, regions, language));
	return plans;
}

/**
 * Rewrites one file.
 * @param {string} rel Its repository-relative path.
 * @param {string} text Its text.
 * @param {Repository} repository What is known of the repository.
 * @returns {{text: string, done: number, left: {hit: object, reason: string}[]}}
 */
function rewrite(rel, text, repository) {
	const language = BY_EXTENSION[path.posix.extname(rel)] ?? BY_EXTENSION[path.posix.basename(rel)];
	const first = rewriteAs(rel, text, language, repository);
	if (!first.left.some(({ reason }) => reason === UNLOADED)) return first;
	const loaded =
		language === 'lua'
			? withLuaTable(text, luaStarts(rel, text, first.left, repository.ids))
			: withLoader({ rel, text, language }, repository.ids);
	return loaded === text ? first : rewriteAs(rel, loaded, language, repository);
}

/** Where the strings of a Lua test or tool that lack the reader start. */
function luaStarts(rel, text, left, ids) {
	if (!/(?:^|\/)tests\//.test(rel) && !rel.startsWith(`${ids.tools}/`)) return [];
	const strings = regionsOf(text, 'lua').filter((r) => r.type === 'string' && r.open.length === 1);
	return left
		.filter(({ reason }) => reason === UNLOADED)
		.flatMap(({ hit }) => strings.find((r) => r.start <= hit.index && hit.index < r.end) ?? [])
		.map(({ start }) => start);
}

/** A converted JavaScript source with its joins of the root written as absolute reads. */
function shortened(rel, text, converted, { specifierOf }) {
	const { makeReader, parse, walk } = javascript;
	const readerOf = (source, ast) => makeReader({ text: source, ast, specifier: specifierOf(rel) });
	return shorten(text, converted, { dir: path.posix.dirname(rel), parse, walk, readerOf, apply });
}

/** Rewrites one file in its language, with the readers it loads. */
function rewriteAs(rel, text, language, repository) {
	const { ids } = repository;
	// A one-segment root before a backslash is found by two patterns: one place, one edit.
	const find = (each) =>
		repository.find(rel, each).filter((hit, i, all) => hit.index !== all[i + 1]?.index);
	const places = placesOf(ids);
	const left = [];
	const hits = find(text).map((hit) => named(hit, text, places));
	if (!hits.length) return { text, done: 0, left };
	const isExpanded = repository.isExpanded(rel);
	const plans = language
		? planSource({ rel, text, language, isExpanded }, hits, repository)
		: [planData({ text, isExpanded }, hits)];
	const converted = apply(
		text,
		plans.flatMap((plan) => plan.edits)
	);
	const out = language === 'javascript' ? shortened(rel, text, converted, repository) : converted;
	const done = plans.reduce((sum, plan) => sum + plan.done, 0);
	for (const plan of plans) left.push(...plan.left);
	// What follows an id may start as a former root did: only current folders count.
	const current = (each) => each.filter((hit) => hit.id).length;
	const remaining = current(find(out).map((hit) => named(hit, out, places)));
	const expected = current(left.map(({ hit }) => hit));
	if (remaining > expected)
		throw new Error(`${rel}: ${remaining} literals remain where ${expected} were left`);
	if (language === 'javascript') javascript.parse(out);
	return { text: out, done, left };
}

module.exports = { rewrite };
