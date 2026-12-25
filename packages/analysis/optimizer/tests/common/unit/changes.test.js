// packages/analysis/optimizer/tests/common/unit/changes.test.js

/**
 * ==============================================================================
 * MODULE: Optimizer Change Cost Tests
 * DESCRIPTION:
 * What an arrangement changes for a reader, on the real engine: which
 * characters move with a key when they are typed through a dead key, on two
 * keys or as their plain form, which are not weighed at all, and that following
 * swaps gives what counting from nothing does.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { E, O, layout, traded, unitOf } = require('../../web/unit/support/small_problem.js');

/** The weight moved, and the whole weight, once two characters have traded places. */
function moved(start, text, [a, b], options) {
	const p = O.problem(E, start, options);
	const cost = O.changeCost(E, p, E.ngramsFromText(text));
	return [cost.moved(traded(p, p.start, a, b)), cost.total];
}

const THREE = { KeyF: 'a', KeyJ: 'b', KeyK: 'c' };

test('a character on two keys is typed on the first', () => {
	const start = layout({ KeyF: 'a', KeyJ: 'b', KeyK: 'a', KeyL: 'c' });
	const p = O.problem(E, start);
	const cost = O.changeCost(E, p, E.ngramsFromText('aaaa'));
	const units = p.units.flatMap((unit, u) => (unit.cells[0] === 'a' ? [u] : []));
	const swap = (u, v) => {
		const out = p.start.slice();
		[out[p.start.indexOf(u)], out[p.start.indexOf(v)]] = [v, u];
		return out;
	};
	assert.equal(cost.moved(swap(units[0], unitOf(p, 'b'))), 4);
	assert.equal(cost.moved(swap(units[1], unitOf(p, 'b'))), 0);
});

test('a character behind a dead key outside the search moves with its letter alone', () => {
	const start = layout(THREE, { dead: { circumflex: { a: 'â' } } });
	start.rows.KeyF[2] = { dead: 'circumflex' };
	assert.deepEqual(moved(start, 'âââ', ['a', 'b']), [3, 3]);
	assert.deepEqual(moved(start, 'âââ', ['b', 'c']), [0, 3]);
});

test('a dead key’s character is weighed only when its key and its letter are typed', () => {
	const rules = { circumflex: { z: 'ẑ', a: 'â' }, diaeresis: { a: 'ä' } };
	const start = layout(THREE, { dead: rules });
	start.rows.KeyL = [{ dead: 'circumflex' }, null, null, null];
	// No key types « z », and none enters the diaeresis.
	assert.deepEqual(moved(start, 'ẑẑẑẑ ää â', ['a', 'b']), [1, 1]);
});

test('a character two dead keys make is typed through the first by name', () => {
	const start = layout(THREE, { dead: { zeta: { b: 'ê' }, alpha: { a: 'ê' } } });
	start.rows.KeyL = [{ dead: 'zeta' }, null, null, null];
	start.rows.KeyO = [{ dead: 'alpha' }, null, null, null];
	assert.deepEqual(moved(start, 'êê', ['a', 'c']), [2, 2]);
	assert.deepEqual(moved(start, 'êê', ['b', 'c']), [0, 2]);
});

test('a fancy character is typed as its plain form only when no key has it', () => {
	const plainForms = E.substitutions();
	assert.equal(plainForms['…'], '...');
	const keys = { KeyF: 'a', KeyJ: 'b', Period: '.' };
	const options = { movePunctuation: true };
	assert.deepEqual(moved(layout(keys), '……', ['.', 'a'], options), [2, 2]);
	const own = layout({ ...keys, KeyK: '…' });
	assert.deepEqual(moved(own, '……', ['.', 'a'], options), [0, 2]);
	assert.deepEqual(moved(own, '……', ['…', 'a'], options), [2, 2]);
});

test('a fancy character with a part no key types is not weighed', () => {
	// The engine's own plain forms repeat one character; one with two is the rule's hard case.
	const engine = Object.assign(Object.create(E), { substitutions: () => ({ œ: 'oe' }) });
	const weighed = (keys) =>
		O.changeCost(engine, O.problem(E, layout(keys)), E.ngramsFromText('œœb')).total;
	assert.equal(weighed({ KeyF: 'o', KeyJ: 'b' }), 1);
	assert.equal(weighed({ KeyF: 'o', KeyJ: 'b', KeyK: 'e' }), 3);
});

test('following swaps gives what counting from nothing does, from any arrangement', () => {
	const start = layout(
		{ KeyF: 'a', KeyJ: 'b', KeyK: 'c', KeyL: 'd' },
		{ dead: { circumflex: { a: 'â', b: 'ĉ' } } }
	);
	start.rows.KeyO = [{ dead: 'circumflex' }, null, null, null];
	const p = O.problem(E, start, { moveSymbols: true });
	const cost = O.changeCost(E, p, E.ngramsFromText('aaaaa bbb cc d ââ ĉ'));
	const random = O.random(4);
	let assignment = traded(p, p.start, 'a', 'c');
	const tracker = cost.tracker(assignment);
	const agree = () => {
		assert.equal(tracker.moved(), cost.moved(assignment));
		assert.equal(tracker.units(), O.changedUnits(p, assignment).length);
	};
	agree();
	const pick = () => p.movable[Math.floor(random() * p.movable.length)];
	for (let i = 0; i < 60; i++) {
		const [a, b] = [pick(), pick()];
		if (a === b) continue;
		const next = assignment.slice();
		[next[assignment.indexOf(a)], next[assignment.indexOf(b)]] = [b, a];
		assert.equal(tracker.trial(a, b), cost.moved(next));
		assert.equal(tracker.unitsAfter(a, b), O.changedUnits(p, next).length);
		agree();
		tracker.swap(a, b);
		assignment = next;
		agree();
	}
});

test('the changes list the heaviest first, those of one weight in the keys’ order', () => {
	const p = O.problem(E, layout({ KeyF: 'a', KeyJ: 'b', KeyK: 'c', KeyL: 'd' }));
	const cost = O.changeCost(E, p, E.ngramsFromText('a b c d d'));
	const arrangement = traded(p, traded(p, p.start, 'a', 'b'), 'c', 'd');
	const { units } = cost.changed(arrangement);
	assert.deepEqual(
		Array.from(units, ({ cells, share }) => [cells[0], share]),
		[
			['d', 40],
			['a', 20],
			['b', 20],
			['c', 20]
		]
	);
	units[0].cells[0] = 'z';
	assert.ok(unitOf(p, 'd') >= 0, 'the list is a copy');
});
