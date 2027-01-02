// tools/test/screen-reader/tab-walk.cjs

/**
 * ==============================================================================
 * MODULE: Screen Reader Tab Walk
 * DESCRIPTION:
 * Walks the Tab stops of a page with a real reader, and judges what it says of each
 * control, then of the choice an arrow moves to from a field that filters a list.
 *
 * FEATURES & RATIONALE:
 * 1. Two walks. The arrow takes the reader into the list, which then says nothing at
 *    its own stop, because the reader already is there: on 2027-01-01 three windows
 *    were red for that. Each stop is heard first, as a user reaches it from the last.
 * ==============================================================================
 */

'use strict';

const controls = require('./control-phrases.cjs');
const { activeChoice, choiceAfterField, focusedControl, focusedId } = require('./dry-reader.cjs');

const nameOf = (control) => control.role + ' ' + control.name;

/** Hears every stop, and keeps in walk.fields those that filter a list. */
async function hearStops(reader, page, limit, walk) {
	const seen = new Set();
	for (let stop = 0; stop < limit; stop++) {
		const from = await focusedId(page);
		const said = await reader.tab();
		walk.spoken += said.length;
		const control = await focusedControl(page);
		if (!control) return;
		const key = nameOf(control);
		if (seen.has(key)) continue;
		seen.add(key);
		walk.heard.push(key + ' ← ' + said.join(' | '));
		const choice = await choiceAfterField(page, from);
		const mismatch =
			choice === null
				? controls.controlMismatch(said.join(', '), control, reader.name)
				: controls.listAfterFieldMismatch(said.join(', '), control, choice, reader.name);
		if (mismatch) walk.problems.push(key + ': ' + mismatch);
		if ((await activeChoice(page)).drives) walk.fields.add(key);
	}
}

/** Hears the choice an arrow moves to: the field keeps the focus meanwhile. */
async function hearChoice(reader, page, control, walk) {
	const key = nameOf(control);
	const moved = await reader.arrow();
	walk.spoken += moved.length;
	walk.heard.push(key + ', arrow down ← ' + moved.join(' | '));
	const { choice } = await activeChoice(page);
	const unsaid = controls.choiceMismatch(moved.join(', '), control.role, choice);
	if (unsaid) walk.problems.push(key + ': ' + unsaid);
}

/**
 * Walks the Tab stops of a page from the top of its content.
 * @param {object} reader - An open reader (readers.cjs).
 * @param {object} page - The page in front of it.
 * @param {number} limit - The most stops walked.
 * @returns {Promise<{spoken: number, heard: string[], problems: string[]}>} How many
 *   phrases were said, what was said of each control, and what was not announced.
 */
async function walkStops(reader, page, limit) {
	const walk = { spoken: 0, heard: [], problems: [], fields: new Set() };
	await reader.toContent(page);
	await hearStops(reader, page, limit, walk);
	const { fields, ...result } = walk;
	if (fields.size) await reader.toContent(page);
	for (let stop = 0; stop < limit && fields.size; stop++) {
		walk.spoken += (await reader.tab()).length;
		const control = await focusedControl(page);
		if (!control) break;
		if (fields.delete(nameOf(control))) await hearChoice(reader, page, control, walk);
	}
	for (const key of fields) walk.problems.push(key + ': not reached again to hear its choices');
	return { ...result, spoken: walk.spoken };
}

module.exports = { walkStops };
