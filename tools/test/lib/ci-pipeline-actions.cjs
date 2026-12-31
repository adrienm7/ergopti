// tools/test/lib/ci-pipeline-actions.cjs

/**
 * ==============================================================================
 * MODULE: Composite Actions Of The CI Pipeline
 * DESCRIPTION:
 * Follows the local composite actions a workflow runs, for ci-pipeline.cjs, and
 * refuses a local call that neither of the two can follow.
 * ==============================================================================
 */

'use strict';

const { fail, indentOf, isComment, trimTrailing } = require('./workflow_lines.cjs');

// A local reusable-workflow call; remote `owner/repo/...@ref` calls are not
// part of this repository's pipeline.
const LOCAL_CALL = /^\s+uses:\s*['"]?\.\/(\.github\/workflows\/[A-Za-z0-9._-]+\.ya?ml)['"]?\s*$/gm;
// A step running a local composite action, at the step-head or step-key column.
const LOCAL_ACTION =
	/^ {6}(?:- | {2})uses:\s*['"]?\.\/(\.github\/actions\/[A-Za-z0-9._-]+)\/?['"]?\s*$/;
// Any local `uses:` key, whatever follows its path.
const ANY_LOCAL_USE = /^\s+(?:- )?uses:\s*['"]?\.\//;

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

/** Refuses a local `uses:` that neither the workflow reader nor the action reader follows. */
function refuseUnreadCalls(lines, rel) {
	let script = -1;
	lines.forEach((line, index) => {
		const ind = indentOf(line);
		if (ind === -1) return;
		// The lines of a block scalar are data: a script may print such a key.
		if (script >= 0 && ind > script) return;
		script = /:\s*[>|][-+]?\s*$/.test(line) ? ind : -1;
		const followed = LOCAL_ACTION.test(line) || line.match(LOCAL_CALL) !== null;
		if (ANY_LOCAL_USE.test(line) && !followed)
			fail(`${rel}:${index + 1}: cannot follow the local call '${line.trim()}'`);
	});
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
	refuseUnreadCalls(lines, rel);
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
		if (within.includes(actionRel)) fail(`${actionRel} runs itself`);
		const action = readAction(actionRel, rel);
		// Read at the column its steps take in the job.
		refuseUnreadCalls(
			action.split('\n').map((line) => `  ${line}`),
			actionRel
		);
		const steps = compositeSteps(action, actionRel).join('\n');
		out.push('', `      # ci-pipeline: steps of ${actionRel}`);
		out.push(inlineActions(steps, actionRel, readAction, [...within, actionRel]));
		index = end - 1;
	}
	return out.join('\n');
}

module.exports = { LOCAL_CALL, inlineActions };
