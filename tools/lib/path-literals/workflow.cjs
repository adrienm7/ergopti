// tools/lib/path-literals/workflow.cjs

/**
 * ==============================================================================
 * MODULE: Path Literals Of Workflows
 * DESCRIPTION:
 * Turns the path literals of a workflow's or a composite action's steps into
 * `${{ env.P_<ID> }}`, which the repo-paths action gives every later step of the
 * job, and adds that action's step where it is missing.
 *
 * FEATURES & RATIONALE:
 * 1. One spelling for every shell: GitHub writes the value before the step's
 *    shell starts, so a quoted text, a here-document, a `with:` value and a
 *    working directory all take the same expression.
 * 2. Only steps after the action read it. Triggers, job keys and the checkout
 *    itself are evaluated before any step and are left with that reason.
 * 3. An expression cannot hold another: a text it starts with a folder, such as the
 *    pattern of a hashFiles, becomes format('{0}/rest', env.P_<ID>).
 * 4. GitHub refuses a value with an expression past 21,000 characters: a script
 *    near that size is left.
 * ==============================================================================
 */

'use strict';

const YAML = require('yaml');
const { isWritten } = require('./hits.cjs');
const { upperName } = require('./names.cjs');

/** GitHub's limit is 21,000 characters; the margin covers the expressions added. */
const LONGEST_VALUE = 20_000;

const ACTION_NAME = 'repo-paths';
const isCheckout = (uses) => /^actions\/checkout@/.test(uses ?? '');
const isReader = (uses) => new RegExp(`^\\./.*/${ACTION_NAME}$`).test(uses ?? '');

/** The step lists of a workflow (one per job) or of a composite action. */
function stepLists(document) {
	const jobs = document.get('jobs');
	const owners = YAML.isMap(jobs) ? jobs.items.map((pair) => pair.value) : [document.get('runs')];
	return owners.map((owner) => owner?.get?.('steps')).filter(YAML.isSeq);
}

/** Every scalar below a node, with its range. */
function scalars(node) {
	const found = [];
	YAML.visit(node, { Scalar: (key, scalar) => void (scalar.range && found.push(scalar)) });
	return found;
}

/** Whether a place stands inside an expression GitHub evaluates: the whole of an `if`. */
function inExpression(text, index, scalar) {
	if (/(?:^|[\s-])if:\s*$/.test(text.slice(0, scalar.range[0]).slice(-80))) return true;
	const open = text.lastIndexOf('${{', index);
	return open >= 0 && text.indexOf('}}', open) > index;
}

/** The rest of a text that starts with a folder inside an expression, or null. */
function restInExpression(text, hit) {
	const from = hit.index + hit.match.length;
	const [rest] = /^\/[^'{}\n]*(?=')/.exec(text.slice(from)) ?? [];
	return text[hit.index - 1] === "'" && text[hit.index - 2] !== "'" && rest ? rest : null;
}

/** The step the list needs before its first reading step, and where it goes. */
function readerStep(text, steps, first, action) {
	const step = steps.items[first];
	const start = text.lastIndexOf('\n', step.range[0]) + 1;
	const indent = /^\s*/.exec(text.slice(start))[0];
	// A comment above the step documents it and stays with it.
	let at = start;
	for (;;) {
		const before = text.lastIndexOf('\n', at - 2) + 1;
		if (before >= at || !/^\s*#/.test(text.slice(before, at))) break;
		at = before;
	}
	return {
		start: at,
		end: at,
		text: `${indent}- name: Read the repository paths\n${indent}  uses: ./${action}\n\n`
	};
}

/** Why one hit of a step cannot be read from the environment. */
function stepReason(text, hit, scalar) {
	if (!hit.id) return 'a former path or a climb';
	if (!isWritten(hit)) return 'a Windows spelling';
	if (inExpression(text, hit.index, scalar) && !restInExpression(text, hit))
		return 'inside an expression';
	return null;
}

/** Why no hit of a step value can be read from the environment, or null. */
function valueReason(scalar, index, { elsewhere, isWorkflow, ready }) {
	// A composite action runs in a checkout its caller made.
	const early = isWorkflow && (ready < 0 || index <= ready);
	if (elsewhere || early) return 'read before the source is checked out in its place';
	const [from, to] = scalar.range;
	return to - from > LONGEST_VALUE ? 'a script too long for an expression' : null;
}

/** The hits of a list of steps, each with the index of its step and the reason to leave it. */
function readSteps(steps, hits, text, context) {
	return steps.items.flatMap((step, index) =>
		scalars(step).flatMap((scalar) =>
			hits
				.filter((hit) => scalar.range[0] <= hit.index && hit.index < scalar.range[1])
				.map((hit) => ({
					hit,
					index,
					scalar,
					reason: valueReason(scalar, index, context) ?? stepReason(text, hit, scalar)
				}))
		)
	);
}

/** The edit of one hit. */
function environmentEdit(text, { hit, scalar }) {
	const variable = `env.P_${upperName(hit.id)}`;
	const end = hit.index + hit.match.length;
	if (!inExpression(text, hit.index, scalar))
		return { start: hit.index, end, text: `\${{ ${variable} }}` };
	const rest = restInExpression(text, hit);
	const read = `format('{0}${rest}', ${variable})`;
	return { start: hit.index - 1, end: end + rest.length + 1, text: read };
}

/**
 * Plans the edits of one file.
 * @param {{text: string, action: string}} file The file and the action's folder.
 * @param {object[]} hits The path literals outside its comments, each with its id.
 * @returns {{edits: object[], left: {hit: object, reason: string}[], done: number}}
 */
function planCode({ text, action }, hits) {
	const document = YAML.parseDocument(text);
	if (document.errors.length) throw document.errors[0];
	const edits = [];
	const reasons = new Map(
		hits.map((hit) => [hit, 'read before any step: a trigger, a job key or a template'])
	);
	for (const steps of YAML.isMap(document.contents) ? stepLists(document) : []) {
		const uses = steps.items.map((step) => step.get?.('uses'));
		const checkout = uses.findIndex(isCheckout);
		const reader = uses.findIndex(isReader);
		const read = readSteps(steps, hits, text, {
			elsewhere: checkout >= 0 && steps.items[checkout].getIn(['with', 'path']),
			isWorkflow: document.has('jobs'),
			ready: reader >= 0 ? reader : checkout
		});
		for (const { hit, reason } of read) reasons.set(hit, reason);
		const taken = read.filter(({ reason }) => !reason);
		edits.push(...taken.map((each) => environmentEdit(text, each)));
		if (taken.length && reader < 0)
			edits.push(readerStep(text, steps, Math.min(...taken.map(({ index }) => index)), action));
	}
	const left = [...reasons]
		.filter(([, reason]) => reason)
		.map(([hit, reason]) => ({ hit, reason }));
	return { edits, left, done: hits.length - left.length };
}

module.exports = { ACTION_NAME, planCode };
