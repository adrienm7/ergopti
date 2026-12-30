// tools/test/lib/ci-pipeline-actions.cjs

/**
 * ==============================================================================
 * MODULE: Composite Actions Of The CI Pipeline
 * DESCRIPTION:
 * Follows the local composite actions a workflow runs, for ci-pipeline.cjs, and
 * holds the few readings of a YAML line both share.
 * ==============================================================================
 */

'use strict';

// A step running a local composite action, at the step-head or step-key column.
const LOCAL_ACTION =
	/^ {6}(?:- | {2})uses:\s*['"]?\.\/(\.github\/actions\/[A-Za-z0-9._-]+)\/?['"]?\s*$/;

/** Returns the column of the first non-space character, or -1 for a blank line. */
function indentOf(line) {
	if (line.trim() === '') return -1;
	return line.length - line.trimStart().length;
}

/** True for a full-line YAML comment. */
function isComment(line) {
	return line.trimStart().startsWith('#');
}

/** Throws a loader error that names the pipeline. */
function fail(message) {
	throw new Error(`[ci-pipeline] ${message}`);
}

/**
 * Drops trailing blank lines, and trailing comments indented at most `maxIndent`,
 * which belong to whatever follows.
 * @param {string[]} lines
 * @param {number} maxIndent
 * @returns {string[]}
 */
function trimTrailing(lines, maxIndent) {
	let end = lines.length;
	while (end > 0) {
		const line = lines[end - 1];
		const ind = indentOf(line);
		if (ind === -1 || (isComment(line) && ind <= maxIndent)) {
			end--;
			continue;
		}
		break;
	}
	return lines.slice(0, end);
}

/**
 * Returns the steps of a composite action file, re-indented from the action's
 * four-space step column to a job's six.
 * @param {string} text Action YAML.
 * @param {string} rel The path to report.
 * @returns {string[]}
 */
function compositeSteps(text, rel) {
	const lines = text.split('\n');
	if (!/^ {2}using:\s*['"]?composite['"]?\s*$/m.test(text))
		fail(`${rel} is not a composite action`);
	const at = lines.findIndex((line) => /^ {2}steps:\s*$/.test(line));
	if (at < 0) fail(`${rel} has no runs.steps block at two spaces`);
	const body = [];
	for (let index = at + 1; index < lines.length; index++) {
		const line = lines[index];
		const ind = indentOf(line);
		if (ind !== -1 && ind <= 2 && !isComment(line)) break;
		body.push(line);
	}
	const kept = trimTrailing(body, 2);
	if (!kept.some((line) => /^ {4}- /.test(line))) fail(`${rel} declares no step`);
	return kept.map((line) => (line.trim() === '' ? '' : `  ${line}`));
}

/**
 * Follows every local composite action a workflow text runs, inserting the
 * action's steps, and those of the actions it runs, after the step that calls it.
 * @param {string} text Workflow YAML.
 * @param {string} rel The workflow path, for errors.
 * @param {(actionRel: string, caller: string) => string} readAction Reads an action file.
 * @param {string[]} [within] The actions being followed, which none of them may run again.
 * @returns {string}
 */
function inlineActions(text, rel, readAction, within = []) {
	const lines = text.split('\n');
	const out = [];
	for (let index = 0; index < lines.length; index++) {
		out.push(lines[index]);
		const call = LOCAL_ACTION.exec(lines[index]);
		if (!call) continue;
		// The call step ends at the next step head or any line at or above it.
		let end = index + 1;
		while (end < lines.length) {
			const ind = indentOf(lines[end]);
			if (ind !== -1 && !isComment(lines[end]) && ind <= 6) break;
			end++;
		}
		while (end > index + 1 && (indentOf(lines[end - 1]) === -1 || isComment(lines[end - 1]))) end--;
		for (let copy = index + 1; copy < end; copy++) out.push(lines[copy]);
		const actionRel = `${call[1]}/action.yml`;
		const chain = [...within, actionRel];
		if (within.includes(actionRel)) fail(`${chain.join(' runs ')}: an action runs itself`);
		const steps = compositeSteps(readAction(actionRel, rel), actionRel).join('\n');
		out.push('', `      # ci-pipeline: steps of ${actionRel}`);
		out.push(inlineActions(steps, actionRel, readAction, chain));
		index = end - 1;
	}
	return out.join('\n');
}

module.exports = { fail, indentOf, inlineActions, isComment, trimTrailing };
