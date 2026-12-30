// tools/test/lib/ci-local-actions.cjs

/**
 * ==============================================================================
 * MODULE: Inline The Local Actions Of A Workflow
 * DESCRIPTION:
 * Inserts the steps of every composite action of this repository after the step
 * that calls it: the steps moved into a shared action still belong to the job
 * that runs them. An action that is one program stays the one step it is.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const { matching } = require('../../lib/path_pattern.cjs');
const { fail, indentOf, isComment, trimTrailing } = require('./ci-yaml-lines.cjs');

// A step running a local composite action, at the step-head or step-key column.
const LOCAL_ACTION = matching`^ {6}(?:- | {2})uses:\s*['"]?\./({github}/actions/[A-Za-z0-9._-]+)/?['"]?\s*$`;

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
 * Whether an action is one program: it has no steps, and its call is all a job
 * shows of it.
 * @param {string} text Action YAML.
 * @returns {boolean}
 */
const isScript = (text) => /^ {2}using:\s*['"]?node\d+['"]?\s*$/m.test(text);

/**
 * Follows every local composite action a workflow text runs, inserting the
 * action's steps after the step that calls it.
 * @param {string} text Workflow YAML.
 * @param {string} rel The workflow path, for errors.
 * @param {(actionRel: string, caller: string) => string} readAction Reads an action file.
 * @returns {string}
 */
function inlineActions(text, rel, readAction) {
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
		const action = readAction(actionRel, rel);
		if (isScript(action)) {
			index = end - 1;
			continue;
		}
		const steps = compositeSteps(action, actionRel);
		const nested = steps.map((line) => LOCAL_ACTION.exec(line)).filter(Boolean);
		if (nested.some((inner) => !isScript(readAction(`${inner[1]}/action.yml`, actionRel))))
			fail(`${actionRel} runs another local action; the loader inlines one level only`);
		out.push('', `      # ci-pipeline: steps of ${actionRel}`, ...steps);
		index = end - 1;
	}
	return out.join('\n');
}

module.exports = { inlineActions };
