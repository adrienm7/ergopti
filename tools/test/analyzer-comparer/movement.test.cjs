// tools/test/analyzer-comparer/movement.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Movement and Rhythm Tables
 * DESCRIPTION:
 * The movement and rhythm tables of the detailed layout, alone and beside a
 * comparison, the kinds of pairs and trigrams, and the refusal to place the
 * tables among too few library layouts.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	E,
	say,
	metric,
	num,
	plus,
	col,
	row,
	figure,
	grid,
	bars,
	drawn,
	run
} = require('./movement-helpers.cjs');

/** Movement and rhythm: every class of both layouts, then their difference. */
async function movementCase(s) {
	const { $, text, engine, shown } = s;
	const pct = (v) => figure(`${num(v, 2)}%`);
	const classes = [...E().MOVEMENT_CLASSES, ...E().MOVEMENT_EXTRA];
	const className = (id) =>
		E().MOVEMENT_EXTRA.includes(id) || id.endsWith('_sfs') ? say(`movement.${id}`) : metric(id);
	const tables = (names, ms) => {
		const pair = ms.length === 2;
		const movement = {
			head: [
				[
					say('movement.class'),
					...names.flatMap((layout) => [
						say('movement.bigrams', { layout }),
						say('movement.skipgrams', { layout })
					]),
					...(pair ? [say('movement.delta_bigrams'), say('movement.delta_skipgrams')] : [])
				].map(col)
			],
			body: classes.map((id) => [
				row(className(id)),
				...ms.flatMap((m) => [pct(m.bigram[id]), pct(m.skipgram[id])]),
				...(pair
					? ['bigram', 'skipgram'].map((kind) => figure(plus(ms[1][kind][id] - ms[0][kind][id], 2)))
					: [])
			])
		};
		const rhythm = {
			head: [
				[
					say('movement.class'),
					...names.flatMap((layout) => [
						say('movement.all', { layout }),
						say('movement.no_thumbs', { layout })
					]),
					...(pair ? [say('movement.delta_all')] : [])
				].map(col)
			],
			body: E().RHYTHM_CLASSES.map((id) => [
				row(className(id)),
				...ms.flatMap((m) => [pct(m.rhythm.all[id]), pct(m.rhythm.noThumbs[id])]),
				...(pair ? [figure(plus(ms[1].rhythm.all[id] - ms[0].rhythm.all[id], 2))] : [])
			])
		};
		return [movement, rhythm];
	};
	for (const [names, ids] of [
		[
			['AZERTY (FR)', 'Mine'],
			['azerty', 'personal']
		],
		[['Mine'], ['personal']]
	]) {
		await shown(...ids);
		const ms = ids.map((id) => engine('movementTable', id));
		assert.deepEqual([grid($('la-movement')), grid($('la-rhythm'))], tables(names, ms));
	}
	assert.equal(s.all('#la-movement button, #la-rhythm button').length, 0);
	assert.equal(text('la-movement-rank-status'), '');
}

/** Neither the user's own layout nor one lacking letters is a reference. */
async function rankTooFewCase(s) {
	const { $, press, text } = s;
	await press('la-movement-rank');
	assert.equal(
		text('la-movement-rank-status'),
		say('movement.rank_too_few', { count: 4, min: 20 })
	);
	assert.equal($('la-movement-rank').disabled, false);
	assert.equal(s.all('#la-movement button').length, 0);
}

/** The kinds of pairs and trigrams, each a share of 100 %. */
async function classesCase(s) {
	const { $ } = s;
	const own = s.last.of('personal');
	const pairs =
		'sfb repeat lsb scissors half_scissors pinky_ring row_jump roll_in roll_out hand_change';
	assert.deepEqual(
		bars($('la-bigram-classes')),
		drawn(
			pairs.split(' ').map((id) => [metric(id), own.metrics[id]]),
			100
		)
	);
	assert.deepEqual(
		bars($('la-trigram-classes')),
		drawn(
			[
				...['roll3_in', 'roll3_out', 'alternation', 'redirect'].map((id) => [metric(id), id]),
				['Roll and hand change', 'roll_mixed'],
				['Same finger twice in a row', 'same_finger']
			].map(([label, id]) => [label, own.trigramClasses[id]]),
			100
		)
	);
}

run('chains', [movementCase, rankTooFewCase, classesCase]);
