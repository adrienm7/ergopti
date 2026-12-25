// tools/test/analyzer-comparer/movement-rank.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Movement Placed Among the Library
 * DESCRIPTION:
 * « Place among the library »: the measure's progress, each cell's percentile
 * among exactly the fewest references, and what ends or withdraws it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { someLayouts } = require('../lib/comparer-mount.cjs');
const { E, metric, run, say } = require('./movement-helpers.cjs');

const REFERENCES = 20;
// More turns of the loop than twenty measures take.
const TURNS = 20000;

const status = (s) => s.text('la-movement-rank-status');
const progress = (done) => say('movement.rank_progress', { done, count: REFERENCES });
const chips = (s) => s.all('#la-movement button, #la-rhythm button');

/**
 * Asks for the place and watches the page answer between two measures, until
 * the button is offered again.
 * @returns {Promise<string[]>} Each different status said, in order.
 */
async function place(s, onStatus = () => {}) {
	const button = s.$('la-movement-rank');
	button.click();
	assert.equal(button.disabled, true);
	const said = [status(s)];
	await onStatus(said[0]);
	for (let turn = 0; button.disabled; turn++) {
		assert.ok(turn < TURNS, 'the measure never ends');
		await new Promise((resolve) => setImmediate(resolve));
		const now = status(s);
		if (now === said.at(-1)) continue;
		said.push(now);
		await onStatus(now);
	}
	return said;
}

/** The chip of a value: what it does better than, a tie counting half. */
function chipOf(label, id, value, values) {
	const better = E().movementBetter(id);
	const ties = values.filter((v) => v === value).length;
	const beaten = values.filter((v) => (better === 'lower' ? v > value : v < value)).length;
	const percent = Math.round((100 * (beaten + ties / 2)) / values.length);
	const kind = better === 'none' ? 'label_neutral' : 'label';
	const words = say(`percentile.${kind}`, { percent, metric: label, count: values.length });
	return [`P${percent}`, `P${percent}, ${words}`];
}

/** Every cell of both tables carries its own class's and column's percentile. */
function chipsAre(s, ids) {
	const library = s.last.results
		.filter((r) => !['personal', 'lacking'].includes(r.layout.id))
		.map((r) => s.engine('movementTable', r.layout.id));
	assert.equal(library.length, REFERENCES);
	const extra = E().MOVEMENT_EXTRA;
	const name = (id) =>
		extra.includes(id) || id.endsWith('_sfs') ? say(`movement.${id}`) : metric(id);
	const expected = (classes, columns) =>
		classes.flatMap((id) =>
			ids.flatMap((layoutId) => {
				const layout = s.last.layouts.get(layoutId).name;
				const own = s.engine('movementTable', layoutId);
				return columns.map(([key, read]) =>
					chipOf(
						`${say(`movement.${key}`, { layout })} · ${name(id)}`,
						id,
						read(own)[id],
						library.map((m) => read(m)[id])
					)
				);
			})
		);
	assert.deepEqual(
		chips(s).map((chip) => [chip.textContent, chip.getAttribute('aria-label')]),
		[
			...expected(E().MOVEMENT_CLASSES.concat(extra), [
				['bigrams', (m) => m.bigram],
				['skipgrams', (m) => m.skipgram]
			]),
			...expected(E().RHYTHM_CLASSES, [
				['all', (m) => m.rhythm.all],
				['no_thumbs', (m) => m.rhythm.noThumbs]
			])
		]
	);
	assert.ok(chips(s).every((chip) => ['td'].includes(chip.parentNode.localName)));
}

/** Twenty references suffice; the page stays in use while they are measured. */
async function placedCase(s) {
	await s.shown('personal', 'aptv3');
	assert.notEqual(s.last.results[0].layout.id, 'personal');
	assert.deepEqual([status(s), chips(s).length], ['', 0]);
	const said = await place(s, async (now) => {
		if (now !== progress(5)) return;
		// Another view and back: the tables wait for the whole library.
		s.$('la-tab-trace').click();
		s.$('la-tab-chains').click();
		assert.deepEqual([status(s), chips(s).length], [progress(5), 0]);
	});
	const done = say('movement.rank_done', { count: REFERENCES });
	assert.deepEqual(said, [...Array.from({ length: REFERENCES }, (_, i) => progress(i + 1)), done]);
	chipsAre(s, ['personal', 'aptv3']);
	// The place holds for another layout of the same comparison.
	await s.shown('aptv3');
	assert.equal(status(s), done);
	chipsAre(s, ['aptv3']);
}

const weigh = (s, value) => {
	const input = s.$('la-weight-sfb');
	input.value = String(value);
	input.dispatchEvent(new Event('input', { bubbles: true }));
};

/** Settings the mark refuses keep the results, but the place was not made with them. */
async function refusedWeightsCase(s) {
	weigh(s, 0);
	assert.match(s.text('la-status'), /^With these settings QWERTY costs/);
	await s.openView('trace');
	await s.openView('chains');
	assert.deepEqual([status(s), chips(s).length], ['', 0]);
	weigh(s, 1);
}

/** A new comparison takes the place made for the last one away. */
async function newTextCase(s) {
	await place(s);
	assert.ok(chips(s).length > 0);
	await s.choose('la-corpus', 'rare');
	assert.deepEqual([status(s), chips(s).length], ['', 0]);
	await s.choose('la-corpus', 'text');
}

/** A change of the comparison ends the measure: nothing more is said or drawn. */
async function changedCase(s) {
	for (const [at, value] of [
		[5, 2],
		[REFERENCES, 3]
	]) {
		let first;
		const said = await place(s, (now) => {
			if (now !== progress(at)) return;
			weigh(s, value);
			assert.equal(status(s), '');
			first = s.$('la-movement').firstChild;
		});
		assert.deepEqual(
			said.slice(0, at),
			Array.from({ length: at }, (_, i) => progress(i + 1))
		);
		assert.deepEqual(said.slice(at), ['']);
		assert.equal(chips(s).length, 0);
		assert.equal(s.$('la-movement').firstChild, first, 'an ended measure redraws nothing');
	}
}

const weights = () =>
	Object.fromEntries(Object.keys(E().defaultWeights()).map((id) => [id, id === 'sfb' ? 1 : 0]));

/** The references' own twenty, the user's layout and one lacking letters. */
const saved = () => ({
	weights: weights(),
	selected: [...someLayouts(60).filter(complete).slice(0, REFERENCES), 'personal', 'lacking']
});

/** Whether a library layout types every letter and the space. */
function complete(id) {
	const layout = E()
		.libraryLayouts()
		.find((l) => l.id === id);
	return !E().analyse(layout, E().ngramsFromText('a'), { keyboard: 'iso' }).incomplete;
}

run('chains', [placedCase, refusedWeightsCase, newTextCase, changedCase], saved);
