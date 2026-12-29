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
const python = require('./python.cjs');
const workflow = require('./workflow.cjs');
const { BY_EXTENSION, STRING_READERS } = require('./languages.cjs');
const { regionsOf } = require('./lexer.cjs');

/**
 * What the rewriter knows of the repository.
 * @typedef {object} Repository
 * @property {(rel: string, text: string) => object[]} find The path literals of a text.
 * @property {Record<string, string>} ids Each path id and its folder.
 * @property {(rel: string) => string} specifierOf How a JavaScript file imports the paths
 *   module, or an empty text.
 */

/** A comment a program reads: it needs its path as it is. */
const DIRECTIVE =
	/shellcheck\s+(?:source|disable)|sourceMappingURL|@import|@source|\bimport\(|<reference|eslint-|#Include/;

const HISTORY = /(?:#|\/\/|--|;)\s*move-folder: history(-begin|-end)?\s*$/;

/** The offsets of the lines the folder mover leaves as written. */
function historySpans(text) {
	const spans = [];
	let offset = 0;
	let open = -1;
	for (const line of text.split('\n')) {
		const mark = HISTORY.exec(line);
		const end = offset + line.length + 1;
		if (mark?.[1] === '-begin') open = offset;
		else if (mark?.[1] === '-end') {
			spans.push([open, end]);
			open = -1;
		} else if (mark && open < 0) spans.push([offset, end]);
		offset = end;
	}
	return spans;
}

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

/** Names the deepest id a slash path stands on: the finder stops at a folder a file follows. */
function named(hit, text, places) {
	const deepest =
		isWritten(hit) &&
		places.find(
			([, folder]) => text.startsWith(folder, hit.index) && endsAt(text, hit.index + folder.length)
		);
	if (deepest) return { ...hit, id: deepest[0], match: deepest[1] };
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
		if (DIRECTIVE.test(line)) left.push({ hit, reason: 'a comment a program reads' });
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
				: !reader.ready(text, hit.index, rel)
					? 'the file does not load its path reader before this line'
					: null;
		const edit = reason ? null : reader.edit(hit, region, text);
		if (edit) edits.push(edit);
		else left.push({ hit, reason: reason ?? 'a string that cannot hold the reader' });
	}
	return { edits, left, done: edits.length };
}

/**
 * Rewrites one file.
 * @param {string} rel Its repository-relative path.
 * @param {string} text Its text.
 * @param {Repository} repository What is known of the repository.
 * @returns {{text: string, done: number, left: {hit: object, reason: string}[]}}
 */
function rewrite(rel, text, repository) {
	const { find, ids, specifierOf } = repository;
	const places = placesOf(ids);
	const history = historySpans(text);
	const left = [];
	const hits = [];
	for (const hit of find(rel, text)) {
		if (history.some(([start, end]) => start <= hit.index && hit.index < end))
			left.push({ hit, reason: 'marked as history' });
		else hits.push(named(hit, text, places));
	}
	const language = BY_EXTENSION[path.posix.extname(rel)] ?? BY_EXTENSION[path.posix.basename(rel)];
	if (!hits.length) return { text, done: 0, left };
	if (!language) {
		for (const hit of hits)
			left.push({ hit, reason: 'data: its reader must expand the ids first' });
		return { text, done: 0, left };
	}
	const regions = regionsFor(text, language);
	const inComment = (hit) =>
		regions.some((r) => r.type === 'comment' && r.start <= hit.index && hit.index < r.end);
	const comments = hits.filter(inComment);
	const code = hits.filter((hit) => !comments.includes(hit));
	const plans = [planComments(rel, text, comments, regions)];
	if (code.length)
		plans.push(
			language === 'javascript'
				? javascript.planCode({ rel, text, specifier: specifierOf(rel) }, code, templater(ids))
				: language === 'python'
					? python.planCode({ rel, text, toolsRoot: ids.tools }, code, regions)
					: language === 'yaml'
						? workflow.planCode({ text, action: actionOf(ids) }, code)
						: planStrings(rel, text, code, regions, language)
		);
	const out = apply(
		text,
		plans.flatMap((plan) => plan.edits)
	);
	const done = plans.reduce((sum, plan) => sum + plan.done, 0);
	for (const plan of plans) left.push(...plan.left);
	const remaining = find(rel, out).length;
	if (remaining > left.length)
		throw new Error(`${rel}: ${remaining} literals remain where ${left.length} were left`);
	if (language === 'javascript') javascript.parse(out);
	return { text: out, done, left };
}

module.exports = { rewrite };
