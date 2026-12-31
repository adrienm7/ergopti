// tools/test/push_gates/gate_evidence.test.cjs

/**
 * ==============================================================================
 * MODULE: Gate Evidence Units
 * DESCRIPTION:
 * Holds what each gate of this repository proves and keeps, over the store of the
 * check runner. A mistake here is a gate that does not run and is reported green.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const Evidence = require('../lib/gate-evidence.cjs');
const { writeJournal } = require('../lib/journal-fixture.cjs');
const { privateRepository } = require('./helpers/private_repository.cjs');

test('what a finished gate proved is what ran and passed', (t) => {
	const journal = fs.mkdtempSync(path.join(os.tmpdir(), 'push-gates-units-'));
	t.after(() => fs.rmSync(journal, { recursive: true, force: true }));
	writeJournal(path.join(journal, 'runner'));
	const { provenUnits, WHOLE } = Evidence;
	for (const gate of ['js', 'cross-cutting', 'feature-js']) {
		assert.deepEqual(provenUnits(gate, {}, { status: 1, journal }), ['ok']);
		assert.deepEqual(provenUnits(gate, {}, { status: 0 }), [], 'no journal, no proof');
	}
	const shards = [
		{ files: ['a', 'b'], red: ['b'] },
		{ files: ['c'], red: [] }
	];
	assert.deepEqual(provenUnits('hs', { files: ['a'] }, { status: 1, shards }), ['a', 'c']);
	assert.equal(WHOLE, 'whole gate');
	assert.deepEqual(provenUnits('format', {}, { status: 0 }), [WHOLE]);
	assert.deepEqual(provenUnits('ahk-suite', { files: ['x'] }, { status: 0 }), ['x']);
	assert.deepEqual(provenUnits('ahk-suite', {}, { status: 0, wine: { notRun: [] } }), [WHOLE]);
	for (const stopped of [
		{ status: 1 },
		{ status: 0, skipped: 'no tool' },
		{ status: 0, error: new Error('x') },
		{ status: 0, signal: 'SIGTERM' },
		{ status: 0, wine: { notRun: ['late'] } }
	])
		assert.deepEqual(provenUnits('format', {}, stopped), []);
	assert.deepEqual(provenUnits('hs', {}, { status: 1, signal: 'SIGKILL', shards }), []);
});

test('what a gate saw its units open is handed over by unit', () => {
	const { openedUnits } = Evidence;
	const shards = [{ opened: { a: ['x'], b: ['y'] } }, { opened: {} }, { opened: { c: [] } }];
	assert.deepEqual(
		[...openedUnits({ shards })],
		[
			['a', ['x']],
			['b', ['y']],
			['c', []]
		]
	);
	assert.deepEqual([...openedUnits({ status: 0 })], []);
});

test('a pass is kept for the commit under test and the history from dev', (t) => {
	const repo = privateRepository(t);
	const base = repo.commit({ 'a.txt': 'a' });
	repo.git('update-ref', 'refs/remotes/origin/dev', base);
	repo.commit({ 'b.txt': 'b' });
	const open = () =>
		Evidence.openEvidence({ root: repo.root, range: `${base}..HEAD`, files: ['b.txt'] });
	open().record('js', ['one']);
	assert.deepEqual([...open().passed('js')], ['one']);
	repo.git('update-ref', '-d', 'refs/remotes/origin/dev');
	assert.deepEqual([...open().passed('js')], []);
});

/** Evidence that answers from two tables: what passed here, and what earlier commits hold. */
const holding = (here, earlier = {}) => {
	const asked = [];
	return {
		asked,
		passed: (gate) => new Set(here[gate] || []),
		carried: (gate, units) => {
			asked.push([gate, units]);
			return new Map(units.filter((unit) => earlier[unit]).map((unit) => [unit, earlier[unit]]));
		}
	};
};

test('without evidence every gate runs as selected', () => {
	const gates = new Map([
		['js', { checks: ['a'] }],
		['cross-cutting', { why: 'always' }]
	]);
	const { left, reused } = Evidence.splitByEvidence(gates, null, ['a']);
	assert.deepEqual([...left], [...gates]);
	assert.equal(reused.size, 0);
});

test('each gate keeps the units nothing proved, and says what it reuses', () => {
	const first = '1'.repeat(40);
	const second = '2'.repeat(40);
	const gates = new Map([
		['js', { checks: ['a', 'b', 'c', 'd', 'e'], why: 'kept' }],
		['feature-js', { checks: ['b'] }],
		['cross-cutting', { why: 'always' }],
		['hs', { files: ['x.lua', 'y.lua'] }],
		['format', { changedOnly: true }],
		['ahk-suite', {}]
	]);
	const evidence = holding(
		{ js: ['a', 'always'], format: [Evidence.WHOLE] },
		{ b: first, c: first, d: second, 'x.lua': second, 'y.lua': second }
	);
	const { left, reused } = Evidence.splitByEvidence(gates, evidence, ['always', 'other']);
	assert.deepEqual(
		[...left],
		[
			['js', { checks: ['e'], why: 'kept' }],
			['cross-cutting', { why: 'always', checks: ['other'] }],
			['ahk-suite', {}]
		]
	);
	const here = (count) => `${count} unit(s) already passed on this exact commit`;
	const from = (count, commit) =>
		`${count} unit(s) passed on ${commit.slice(0, 10)} and nothing changed since reaches them`;
	assert.deepEqual(
		[...reused],
		[
			['js', [here(1), from(2, first), from(1, second)].join('; ')],
			['feature-js', from(1, first)],
			['cross-cutting', here(1)],
			['hs', from(2, second)],
			['format', here(1)]
		]
	);
	assert.deepEqual(evidence.asked, [
		['js', ['b', 'c', 'd', 'e']],
		['js', ['b']],
		['js', ['other']],
		['hs', ['x.lua', 'y.lua']],
		['ahk-suite', [Evidence.WHOLE]]
	]);
});

test('the gates that run JS checks share their evidence', () => {
	assert.deepEqual(['js', 'cross-cutting', 'feature-js', 'hs'].map(Evidence.evidenceName), [
		'js',
		'js',
		'js',
		'hs'
	]);
});
