// tools/test/push_gates/gate_evidence.test.cjs

/**
 * ==============================================================================
 * MODULE: Gate Evidence Units
 * DESCRIPTION:
 * Holds what gate-evidence.cjs may call already passed: only units that ran and
 * passed, on this very commit, host and day, for a change it had wholly seen. A
 * mistake here is a gate that does not run and is reported green.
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

const DAY_MS = 24 * 60 * 60 * 1000;
const NOW = 1e12;

/** A repository with two commits, origin/dev on the first, and the evidence of its head. */
function verified(t) {
	const repo = privateRepository(t);
	const base = repo.commit({ 'a.txt': 'a' });
	repo.git('update-ref', 'refs/remotes/origin/dev', base);
	const head = repo.commit({ 'b.txt': 'b' });
	const open = (options = {}) =>
		Evidence.openEvidence({
			root: repo.root,
			range: `${base}..HEAD`,
			files: ['b.txt', 'a.txt'],
			now: () => NOW,
			host: 'host',
			...options
		});
	const passed = (options, gate = 'js') => [...open(options).passed(gate)];
	const store = path.join(repo.root, '.git', 'ergopti-gate-evidence');
	return { repo, base, head, open, passed, store };
}

test('a record holds the files and the units in order, under the commit, history and host', (t) => {
	const { base, head, open, store } = verified(t);
	open().record('js', ['two', 'one', 'two']);
	open().record('js', ['three', 'one']);
	open({ files: ['a.txt'] }).record('js', ['four']);
	open().record('hs', ['x.lua']);
	const file = path.join(store, `${head}.json`);
	assert.deepEqual(fs.readdirSync(store), [`${head}.json`]);
	const text = fs.readFileSync(file, 'utf8');
	assert.ok(text.endsWith('}\n'));
	assert.deepEqual(JSON.parse(text), {
		schema_version: 1,
		key: { commit: head, integration: base, host: 'host' },
		recorded_at: NOW,
		units: {
			js: [
				{ files: ['a.txt', 'b.txt'], units: ['one', 'three', 'two'] },
				{ files: ['a.txt'], units: ['four'] }
			],
			hs: [{ files: ['a.txt', 'b.txt'], units: ['x.lua'] }]
		}
	});
});

test('a pass holds for the files it saw, its gate and its host', (t) => {
	const { open, passed } = verified(t);
	open().record('js', ['one']);
	open({ files: ['a.txt'] }).record('js', ['narrow']);
	assert.deepEqual(passed(), ['one']);
	assert.deepEqual(passed({ files: ['a.txt'] }), ['one', 'narrow']);
	assert.deepEqual(passed({ files: ['a.txt', 'c.txt'] }), []);
	assert.deepEqual(passed({ host: 'other' }), []);
	assert.deepEqual(passed({}, 'hs'), []);
});

test('a pass holds less than a day, and never comes from the future', (t) => {
	const { open, passed } = verified(t);
	open().record('js', ['one']);
	assert.equal(Evidence.MAX_AGE_MS, DAY_MS);
	assert.deepEqual(passed({ now: () => NOW + DAY_MS - 1 }), ['one']);
	assert.deepEqual(passed({ now: () => NOW + DAY_MS }), []);
	assert.deepEqual(passed({ now: () => NOW - 1 }), []);
});

test('without a clock or a host of its own, the evidence is dated now and of this host', (t) => {
	const { repo, base, head, store } = verified(t);
	const own = Evidence.openEvidence({ root: repo.root, range: `${base}..HEAD`, files: [] });
	own.record('js', ['one']);
	assert.deepEqual([...own.passed('js')], ['one']);
	const record = JSON.parse(fs.readFileSync(path.join(store, `${head}.json`), 'utf8'));
	assert.ok(Math.abs(record.recorded_at - Date.now()) < 60000);
	assert.equal(record.key.host, Evidence.hostFingerprint());
	assert.deepEqual([...own.carried('js', ['two'])], [], 'nothing is carried unless asked');
});

test('a tree that is not exactly the head of the range has no evidence', (t) => {
	const { repo, base, head, open, passed } = verified(t);
	assert.equal(open({ range: null }), null);
	assert.equal(open({ range: 'HEAD' }), null);
	assert.equal(open({ range: `${base}..${base}` }), null);
	assert.ok(open({ range: `${base}...${head}` }), 'both spellings of a range name their head');
	const started = open();
	repo.write({ 'new.txt': 'x' });
	assert.equal(open(), null);
	started.record('js', ['during an edit']);
	fs.rmSync(path.join(repo.root, 'new.txt'));
	assert.deepEqual(passed(), []);
	started.record('js', []);
	assert.equal(fs.existsSync(path.join(repo.root, '.git', 'ergopti-gate-evidence')), false);
	repo.git('update-ref', '-d', 'refs/remotes/origin/dev');
	started.record('js', ['one']);
	assert.deepEqual(passed(), [], 'the history between them is part of the key');
});

test('a damaged, foreign or older record proves nothing, and the next one replaces it', (t) => {
	const { head, open, passed, store } = verified(t);
	open().record('js', ['one']);
	const file = path.join(store, `${head}.json`);
	const text = fs.readFileSync(file, 'utf8');
	for (const damaged of ['', 'null', '{}', text.slice(0, -9), text.replace('":1,', '":2,')]) {
		fs.writeFileSync(file, damaged);
		assert.deepEqual(passed(), [], damaged.slice(0, 40));
	}
	open().record('js', ['two']);
	assert.deepEqual(passed(), ['two']);
	fs.rmSync(file);
	fs.mkdirSync(file);
	assert.throws(() => passed(), { code: 'EISDIR' }, 'an unreadable store is an error');
});

test('the earlier commits of this host are handed over, the newest first', (t) => {
	const { repo, head, open } = verified(t);
	open().record('js', ['one']);
	const at = (files, now, options = {}) => {
		const commit = repo.commit(files);
		open({ ...options, now: () => now }).record('js', [commit.slice(0, 7)]);
		return commit;
	};
	const newer = at({ 'c.txt': '1' }, NOW + 5);
	at({ 'c.txt': '2' }, NOW + 6, { host: 'other' });
	const old = at({ 'c.txt': '3' }, NOW - DAY_MS);
	Evidence.openBaseResults({ root: repo.root, base: head, now: () => NOW, host: 'host' }).record(
		'js',
		{ one: 'red' }
	);
	repo.commit({ 'c.txt': '4' });
	const seen = [];
	const evidence = open({
		now: () => NOW + 7,
		carrierOf: (earlier) => {
			seen.push(earlier);
			return (gate, units) => new Map([[`${gate} ${units}`, 'commit']]);
		}
	});
	assert.deepEqual(seen, [], 'nothing is read before it is asked');
	assert.deepEqual([...evidence.carried('js', ['one'])], [['js one', 'commit']]);
	evidence.carried('js', ['two']);
	const files = ['a.txt', 'b.txt'];
	assert.deepEqual(seen, [
		[
			{ commit: newer, units: { js: [{ files, units: [newer.slice(0, 7)] }] } },
			{ commit: head, units: { js: [{ files, units: ['one'] }] } }
		]
	]);
	assert.ok(!JSON.stringify(seen).includes(old));
});

test('the commit under test is no earlier one, and an empty store is none', (t) => {
	const { open } = verified(t);
	const seen = [];
	const carrierOf = (earlier) => {
		seen.push(earlier);
		return () => new Map();
	};
	open({ carrierOf }).carried('js', ['one']);
	open().record('js', ['one']);
	open({ carrierOf }).carried('js', ['one']);
	assert.deepEqual(seen, [[], []]);
});

test('the store keeps the records written last', (t) => {
	const { repo, head, open, store } = verified(t);
	fs.mkdirSync(store);
	for (let index = 0; index < Evidence.MAX_RECORDS; index += 1) {
		const file = path.join(store, `${String(index).padStart(3, '0')}.json`);
		fs.writeFileSync(file, '{}');
		fs.utimesSync(file, 1000 + index, 1000 + index);
	}
	fs.writeFileSync(path.join(store, 'notes.txt'), '');
	assert.equal(Evidence.MAX_RECORDS, 50);
	open().record('js', ['one']);
	const names = fs.readdirSync(store).sort();
	assert.equal(names.length, 51);
	assert.ok(!names.includes('000.json') && names.includes('001.json'));
	assert.ok(names.includes(`${head}.json`) && names.includes('notes.txt'));
	assert.ok(repo.root);
});

test('a record another run removes at the same time is no error', (t) => {
	const { open, passed, store } = verified(t);
	fs.mkdirSync(store);
	for (let index = 0; index <= Evidence.MAX_RECORDS; index += 1)
		fs.writeFileSync(path.join(store, `${String(index).padStart(3, '0')}.json`), '{}');
	const stat = fs.statSync;
	t.mock.method(fs, 'statSync', (file, options) => {
		const name = path.basename(String(file));
		if (name === '000.json') fs.rmSync(file, { force: true });
		const found = stat(file, options);
		if (name === '001.json') {
			fs.rmSync(file, { force: true });
			return { mtimeMs: 1 };
		}
		return found;
	});
	open().record('js', ['one']);
	assert.equal(fs.existsSync(path.join(store, '000.json')), false);
	assert.equal(fs.readdirSync(store).length, Evidence.MAX_RECORDS);
	t.mock.restoreAll();
	assert.deepEqual(passed(), ['one']);
});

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

test('the result of a base is kept for its commit and host, unit by unit', (t) => {
	const { repo, base, head, store } = verified(t);
	const at = (options = {}) =>
		Evidence.openBaseResults({
			root: repo.root,
			base: 'origin/dev',
			now: () => NOW,
			host: 'host',
			...options
		});
	assert.equal(at().get('js', 'one'), null);
	at().record('js', { one: 'red', two: 'green' });
	at().record('js', { two: 'red' });
	at().record('hs', { x: 'green' });
	assert.deepEqual(fs.readdirSync(store), [`base-${base}.json`]);
	assert.deepEqual(
		['one', 'two', 'three', 'toString'].map((unit) => at().get('js', unit)),
		['red', 'red', null, null]
	);
	assert.equal(at().get('hs', 'x'), 'green');
	assert.equal(at().get('hs', 'one'), null);
	assert.equal(at({ base: head }).get('js', 'one'), null);
	assert.equal(at({ host: 'other' }).get('js', 'one'), null);
	assert.equal(at({ now: () => NOW + DAY_MS }).get('js', 'one'), null);
	const own = Evidence.openBaseResults({ root: repo.root, base });
	own.record('js', { three: 'green' });
	assert.equal(own.get('js', 'three'), 'green');
	assert.equal(at({ now: Date.now, host: Evidence.hostFingerprint() }).get('js', 'three'), 'green');
});

test('what a missing base says is kept for this run alone', (t) => {
	const { repo, store } = verified(t);
	const open = () => Evidence.openBaseResults({ root: repo.root, base: 'gone' });
	const lost = open();
	assert.equal(lost.get('js', 'one'), null);
	lost.record('js', { one: 'red', two: 'green' });
	assert.deepEqual([lost.get('js', 'one'), lost.get('js', 'two')], ['red', 'green']);
	assert.equal(lost.get('hs', 'one'), null);
	assert.equal(open().get('js', 'one'), null);
	assert.equal(fs.existsSync(store), false);
});
