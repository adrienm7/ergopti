// tests/verdict.test.cjs

/**
 * ==============================================================================
 * TEST MODULE: Whose Red It Is
 * DESCRIPTION:
 * Each red falls in one class, from what was run, and an unfinished journal never
 * makes a check green.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { temporaryPrefix } = require('../src/identity.cjs');
const Verdict = require('../src/verdict.cjs');
const { privateRepository } = require('./helpers/private_repository.cjs');
const { temporaryFolder } = require('./helpers/temporary_folder.cjs');

/** Classifies these reds, with what the re-run and the base were asked. */
function classify(failed, options = {}) {
	const asked = { retry: [], baseline: [], changed: 0 };
	const verdict = Verdict.classifyFailures({
		failed,
		requiresOf: (id) => [`need of ${id}`],
		missing: (names) => (names[0] === 'need of absent' ? [{ name: 'tool', why: 'gone' }] : []),
		retry: (ids) => {
			asked.retry.push(ids);
			return ids.filter((id) => id !== 'once');
		},
		baseline: (ids) => {
			asked.baseline.push(ids);
			return { failed: ['old', 'unsure'], unknown: ['unsure'] };
		},
		...options
	});
	return { verdict, asked };
}

test('each red falls in one class, from what was run', () => {
	const { verdict, asked } = classify(['absent', 'once', 'old', 'unsure', 'new']);
	assert.deepEqual(verdict, {
		environment: [{ id: 'absent', missing: [{ name: 'tool', why: 'gone' }] }],
		passedAlone: ['once'],
		preExisting: ['old'],
		blocking: ['unsure', 'new'],
		changedFiles: []
	});
	assert.deepEqual(asked, {
		retry: [['once', 'old', 'unsure', 'new']],
		baseline: [['old', 'unsure', 'new']],
		changed: 0
	});
});

test('nothing is run again when nothing is left to explain', () => {
	const { verdict, asked } = classify(['absent']);
	assert.deepEqual(asked.retry, []);
	assert.deepEqual(asked.baseline, []);
	assert.deepEqual(verdict.blocking, []);
	assert.equal(classify(['new'], { retry: null }).verdict.blocking.length, 1);
});

test('the tracked files matter only to a red that passed again', () => {
	let looked = 0;
	const changedFiles = () => {
		looked += 1;
		return ['a.json'];
	};
	assert.deepEqual(classify(['new'], { changedFiles }).verdict.changedFiles, []);
	assert.equal(looked, 0);
	const { verdict } = classify(['once', 'new'], { changedFiles });
	assert.deepEqual(verdict.passedAlone, []);
	assert.deepEqual(verdict.blocking, ['once', 'new']);
	assert.deepEqual(verdict.changedFiles, ['a.json']);
});

test('a deleted tracked file is a change, and a folder without Git an error', (t) => {
	const repo = privateRepository(t);
	repo.commit({ 'a.txt': 'a', 'b.txt': 'b' });
	fs.rmSync(path.join(repo.root, 'b.txt'));
	const changed = Verdict.watchTrackedFiles(repo.root);
	assert.deepEqual(changed(), []);
	repo.write({ 'b.txt': 'b' });
	fs.rmSync(path.join(repo.root, 'a.txt'));
	assert.deepEqual(changed().sort(), ['a.txt', 'b.txt']);
	const bare = temporaryFolder(t, 'bare');
	assert.throws(() => Verdict.watchTrackedFiles(bare), {
		message: new RegExp(
			`^the tracked files of ${bare.replaceAll('\\', '\\\\')} cannot be read: .+`,
			's'
		)
	});
});

test('a verdict says one line for each class it holds, and nothing of the others', () => {
	const empty = { environment: [], passedAlone: [], preExisting: [], blocking: [] };
	assert.deepEqual(Verdict.describeVerdict(empty), []);
	const missing = [
		{ name: 'go', why: 'absent' },
		{ name: 'zstd', why: 'broken' }
	];
	assert.deepEqual(
		Verdict.describeVerdict({
			environment: [
				{ id: 'a', missing },
				{ id: 'b', missing: missing.slice(1) }
			],
			changedFiles: ['x.json', 'y.json'],
			passedAlone: ['c', 'd'],
			preExisting: ['e', 'f'],
			blocking: ['g', 'h']
		}),
		[
			'not run here (runs in CI): a — go: absent; zstd: broken',
			'not run here (runs in CI): b — zstd: broken',
			'a re-run proves nothing: tracked files changed during the run: x.json, y.json',
			'passed when re-run alone: c, d',
			'pre-existing (also red on the base): e, f',
			'introduced by this change (green or absent on the base): g, h'
		]
	);
});

/** A folder of journals: one runner for each list of rows. */
function journals(t, ...runners) {
	const folder = temporaryFolder(t, 'journals');
	runners.forEach((rows, index) => {
		fs.mkdirSync(path.join(folder, `runner ${index}`));
		fs.writeFileSync(
			path.join(folder, `runner ${index}`, 'timings.ndjson'),
			rows.map((row) => `${JSON.stringify(row)}\n`).join('\n')
		);
	});
	fs.writeFileSync(path.join(folder, 'other.ndjson'), 'not a journal');
	fs.mkdirSync(path.join(folder, 'deep', 'timings.ndjson'), { recursive: true });
	return folder;
}
const start = (id) => ({ type: 'start', check_id: id });
const result = (id, status) => ({ type: 'result', check_id: id, status });

test('a red outlives every other row of its check, and an unfinished check is red', (t) => {
	const folder = journals(
		t,
		[result('red', 'FAIL'), start('red'), result('red', 'PASS'), start('ok'), result('ok', 'PASS')],
		[result('late', 'PASS'), start('late'), start('cut'), result('late', 'FAIL')]
	);
	assert.deepEqual(Verdict.checksFromJournals(folder), {
		red: ['red', 'late', 'cut'],
		passed: ['ok'],
		complete: false
	});
});

test('the journals are whole when every runner wrote its last row', (t) => {
	const end = { type: 'complete' };
	const complete = (...runners) => Verdict.checksFromJournals(journals(t, ...runners)).complete;
	assert.equal(complete([start('a'), end]), true);
	assert.equal(complete([end], [end]), true);
	assert.equal(complete([end], [start('a')]), false);
	assert.equal(complete([start('a')], [end]), false);
	assert.equal(complete(), false, 'no runner wrote anything');
	assert.deepEqual(Verdict.checksFromJournals(path.join(os.tmpdir(), temporaryPrefix('absent'))), {
		red: [],
		passed: [],
		complete: false
	});
});

test('one red alone is run again, and a verdict of one class says it', () => {
	const { verdict } = classify(['once']);
	assert.deepEqual(verdict.passedAlone, ['once']);
	assert.deepEqual(verdict.blocking, []);
	const none = {
		environment: [],
		changedFiles: [],
		passedAlone: [],
		preExisting: [],
		blocking: []
	};
	assert.deepEqual(Verdict.describeVerdict(none), []);
	for (const [name, words] of [
		['changedFiles', 'a re-run proves nothing: tracked files changed during the run: x'],
		['passedAlone', 'passed when re-run alone: x'],
		['preExisting', 'pre-existing (also red on the base): x'],
		['blocking', 'introduced by this change (green or absent on the base): x']
	])
		assert.deepEqual(Verdict.describeVerdict({ ...none, [name]: ['x'] }), [words]);
});

test('a file edited before the run is a change only once edited again', (t) => {
	const repo = privateRepository(t);
	repo.commit({ 'a.txt': 'a' });
	repo.write({ 'a.txt': 'edited' });
	const changed = Verdict.watchTrackedFiles(repo.root);
	assert.deepEqual(changed(), []);
	repo.write({ 'a.txt': 'edited again' });
	assert.deepEqual(changed(), ['a.txt']);
});

test('the last row of a journal names no check', (t) => {
	const folder = journals(t, [result('ok', 'PASS'), { type: 'complete' }]);
	assert.deepEqual(Verdict.checksFromJournals(folder), {
		red: [],
		passed: ['ok'],
		complete: true
	});
});
