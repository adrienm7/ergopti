// tools/test/svelte-site/server/site_server_layout_history.test.mjs

/**
 * ==============================================================================
 * MODULE: Layout History Behavior
 * DESCRIPTION:
 * Runs lib/server/layout_history.server.js over the versions' own files: every
 * version is there, each says what changed since the one before it on the same
 * keyboard, and the drawing marks the keys the list names.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadServerModule } from '../support/mutation-site-server-loader.mjs';

const { layoutHistory } = await loadServerModule('layout_history.server.js');
const history = { en: await layoutHistory('en'), fr: await layoutHistory('fr') };
const all = history.en.series.flatMap(({ steps }) => steps);
const step = (id) => all.find((candidate) => candidate.id === id);
const marks = (id, name) =>
	step(id)
		.drawings.join('')
		.match(new RegExp(`class="[^"]*\\b${name}(?=[ "])`, 'g'))?.length ?? 0;

test('every version is there, from the Optimot drafts to the released files', () => {
	assert.deepEqual(
		history.en.series.map(({ id, steps }) => [id, steps.length]),
		[
			['optimot', 7],
			['optim7_ergodox', 37],
			['optim7_iso', 23],
			['tests', 14],
			['released', 8]
		]
	);
	assert.equal(history.en.count, all.length);
	assert.equal(all[0].id, 'optimot_ergodox_v1');
	assert.equal(all.at(-1).id, 'ergopti_v2.2.2');
});

test('a step says what moved since the version before on the same keyboard', () => {
	assert.deepEqual(step('ergopti_v2.1.1').moves, { moved: ['g', 'c'], added: [], removed: [] });
	assert.deepEqual(step('optim7_ergodox_v5').moves, { moved: [], added: ['ê'], removed: [] });
	assert.deepEqual(step('optim7_ergodox_v1').compared, { series: 'optimot', version: 7 });
	assert.deepEqual(step('ergopti_v1.0.1').compared, { series: 'optim7_iso', version: 36 });
	for (const id of ['optimot_ergodox_v1', 'optim7_iso_v6', 'optim7_iso_unnumbered'])
		assert.deepEqual([step(id).compared, step(id).changes], [undefined, []], id);
});

test('the list of a step names each changed key, and the drawing marks as many', () => {
	const [change] = step('optim7_ergodox_v5').changes;
	assert.deepEqual(change, {
		line: 'bottom',
		half: 'left',
		rank: 1,
		before: 'Escape',
		after: 'ê Ê'
	});
	for (const { id, changes } of all)
		assert.equal(marks(id, 'changed') + marks(id, 'changed-layer'), changes.length, id);
	assert.ok(marks('optim7_ergodox_v24', 'changed-layer') === 3);
});

test('a letter the name of a file says moved, and that did not, is told', () => {
	assert.deepEqual(
		all
			.filter(({ unmoved }) => unmoved.length > 0)
			.map(({ id, unmoved }) => [id, unmoved.join('')]),
		[
			['optim7_ergodox_v1', 'wx'],
			['optim7_ergodox_v5', 'q'],
			['optim7_ergodox_v6', 'êv'],
			['optim7_ergodox_v27', 'p']
		]
	);
});

test('a sign nobody could read is said so, in the language of the page', () => {
	const french = history.fr.series[1].steps[0];
	assert.ok(french.changes.some(({ before }) => before === '- 7 signe illisible'));
	assert.equal(french.note, 'TSRN devient SNTR, et le W échange sa place avec le X.');
});

test('only an ISO version is measured, and only a recorded date is given', () => {
	assert.ok(all.every(({ board, measures }) => Boolean(measures) === (board === 'iso')));
	assert.deepEqual(
		step('ergopti_v2.2.2').measures.map(({ id }) => id),
		['sfb', 'roll_in']
	);
	assert.deepEqual(
		all.filter(({ date }) => date).map(({ id }) => id),
		['ergopti_v2.2.0', 'ergopti_v2.2.1']
	);
});
