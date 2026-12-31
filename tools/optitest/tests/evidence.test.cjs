// tests/evidence.test.cjs

/**
 * ==============================================================================
 * TEST MODULE: Results Kept
 * DESCRIPTION:
 * Only units that ran and passed, on this very commit, host and day, for a change it
 * had wholly seen, are called already passed. A mistake here is a check that does not
 * run and is reported green.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { test } = require('node:test');
const Evidence = require('../src/evidence.cjs');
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
			integration: 'refs/remotes/origin/dev',
			now: () => NOW,
			host: 'host',
			...options
		});
	const passed = (options, gate = 'js') => [...open(options).passed(gate)];
	const store = path.join(repo.root, '.git', Evidence.STORE_NAME);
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
		schema_version: 2,
		key: { commit: head, host: 'host' },
		recorded_at: NOW,
		units: {
			js: [
				{ start: base, files: ['a.txt', 'b.txt'], units: ['one', 'three', 'two'] },
				{ start: base, files: ['a.txt'], units: ['four'] }
			],
			hs: [{ start: base, files: ['a.txt', 'b.txt'], units: ['x.lua'] }]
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

test('the same commit pushed to a second branch runs nothing again but what reads the range', (t) => {
	const { repo, head, passed, open } = verified(t);
	const isBound = (gate, unit) => {
		assert.equal(gate, 'windows');
		return unit === 'ratchet';
	};
	open({ files: ['a.txt'] }).record('windows', ['one.lua', 'ratchet', 'two.lua']);
	// The second branch starts elsewhere, so its range holds more files.
	const second = { files: ['a.txt', 'b.txt', 'other.txt'], range: `${head}..HEAD`, isBound };
	assert.deepEqual(passed(second, 'windows'), ['one.lua', 'two.lua']);
	repo.git('update-ref', 'refs/remotes/origin/dev', head);
	const moved = { files: ['a.txt'], isBound };
	assert.deepEqual(passed(moved, 'windows'), ['one.lua', 'two.lua'], 'dev moved meanwhile');
	open(moved).record('windows', ['ratchet']);
	assert.deepEqual(passed(moved, 'windows').sort(), ['one.lua', 'ratchet', 'two.lua']);
	assert.deepEqual(passed({ ...moved, host: 'other' }, 'windows'), []);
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
	const own = Evidence.openEvidence({
		root: repo.root,
		range: `${base}..HEAD`,
		files: [],
		integration: 'refs/remotes/origin/dev'
	});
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
	assert.equal(fs.existsSync(path.join(repo.root, '.git', Evidence.STORE_NAME)), false);
	repo.git('update-ref', '-d', 'refs/remotes/origin/dev');
	started.record('js', ['one']);
	assert.deepEqual(passed(), [], 'the history between them is part of the key');
});

test('a damaged, foreign or older record proves nothing, and the next one replaces it', (t) => {
	const { head, open, passed, store } = verified(t);
	open().record('js', ['one']);
	const file = path.join(store, `${head}.json`);
	const text = fs.readFileSync(file, 'utf8');
	for (const damaged of ['', 'null', '{}', text.slice(0, -9), text.replace('":2,', '":1,')]) {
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
	const { repo, base, head, open } = verified(t);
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
	const told = seen.map((list) => list.map(({ commit, units }) => ({ commit, units })));
	assert.deepEqual(told, [
		[
			{ commit: newer, units: { js: [{ start: base, files, units: [newer.slice(0, 7)] }] } },
			{ commit: head, units: { js: [{ start: base, files, units: ['one'] }] } }
		]
	]);
	assert.ok(!JSON.stringify(seen).includes(old));
});

test('what a unit opened comes back with its commit, for the host that saw it', (t) => {
	const { repo, head, open, store } = verified(t);
	const opened = new Map([
		['one', new Set(['x', 'y'])],
		['red', ['z']]
	]);
	open().record('lua', ['one', 'two'], opened);
	assert.ok(fs.readdirSync(store).includes(`${head}.reads`));
	repo.commit({ 'c.txt': '1' });
	const openedBy = (options) => {
		let found = null;
		const carrierOf = ([earlier]) => {
			found = earlier.openedBy;
			return () => new Map();
		};
		open({ carrierOf, ...options }).carried('lua', ['one']);
		return found;
	};
	const known = openedBy();
	assert.deepEqual([...known('lua', 'one')], ['x', 'y']);
	assert.equal(known('lua', 'two'), null);
	assert.equal(known('lua', 'red'), null, 'what did not pass is not kept');
	const file = path.join(store, `${head}.reads`);
	fs.writeFileSync(file, fs.readFileSync(file, 'utf8').replace('"host"', '"hosts"'));
	assert.equal(openedBy()('lua', 'one'), null);
	open().record('js', ['one']);
	const names = fs.readdirSync(store).filter((name) => name.endsWith('.reads'));
	assert.deepEqual(names, [`${head}.reads`], 'nothing known, nothing written');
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
	for (const name of ['000', '001']) fs.writeFileSync(path.join(store, `${name}.reads`), '');
	assert.equal(Evidence.MAX_RECORDS, 50);
	open().record('js', ['one']);
	const names = fs.readdirSync(store).sort();
	assert.equal(names.length, 52);
	assert.ok(!names.includes('000.reads') && names.includes('001.reads'));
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

test('what is reused is said with where it comes from', () => {
	const first = '1'.repeat(40);
	const second = '2'.repeat(40);
	const carried = new Map([
		['a', first],
		['b', first],
		['c', second]
	]);
	assert.equal(
		Evidence.describeReuse(1, carried),
		[
			'1 unit(s) already passed on this exact commit',
			'2 unit(s) passed on 1111111111 and nothing changed since reaches them',
			'1 unit(s) passed on 2222222222 and nothing changed since reaches them'
		].join('; ')
	);
	assert.equal(Evidence.describeReuse(0, new Map()), '');
});

test('a missing base is asked without a word on the terminal', (t) => {
	const { repo } = verified(t);
	const script = `require(${JSON.stringify(require.resolve('../src/evidence.cjs'))})
		.openBaseResults({ root: ${JSON.stringify(repo.root)}, base: 'gone' });`;
	const done = spawnSync(process.execPath, ['-e', script], { encoding: 'utf8' });
	assert.deepEqual([done.status, done.stderr], [0, '']);
});

test('many earlier commits come in the order they were verified', (t) => {
	const { repo, open } = verified(t);
	const commits = Array.from({ length: 6 }, (_, at) => {
		const commit = repo.commit({ 'c.txt': String(at) });
		open({ now: () => NOW + at }).record('js', ['one']);
		return commit;
	});
	repo.commit({ 'c.txt': 'last' });
	let seen = null;
	const carrierOf = (earlier) => {
		seen = earlier.map(({ commit }) => commit);
		return () => new Map();
	};
	open({ now: () => NOW + 9, carrierOf }).carried('js', ['one']);
	assert.deepEqual(seen, commits.reverse());
});
