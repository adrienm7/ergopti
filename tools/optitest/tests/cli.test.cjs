// tests/cli.test.cjs

/**
 * ==============================================================================
 * MODULE: Commands Tests
 * DESCRIPTION:
 * Types the commands in a small repository: real checks, real Git, a real trace.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { main } = require('../src/cli.cjs');
const { shop } = require('./helpers/shop.cjs');

const HAS_STRACE = spawnSync('strace', ['-V']).status === 0;
const traced = (name, body) => test(name, { skip: !HAS_STRACE && 'it needs strace' }, body);

traced('a change runs the checks that read it, and a second run none of them', async (t) => {
	const { commit, open, type } = shop(t);
	assert.equal(await open(), 0);
	commit({ 'shop/prices.txt': 'good too' });
	const plan = await type('plan');
	assert.deepEqual(plan.said, [
		'1 changed file(s), 1 check(s) to run.',
		'  prices: reads a changed file'
	]);
	const first = await type('run');
	assert.deepEqual([first.code, first.ran], [0, ['prices PASS']]);
	const second = await type('run');
	assert.deepEqual([second.code, second.ran], [0, []]);
	assert.match(second.text, /1 unit\(s\) already passed on this exact commit; not run again\./);
	assert.deepEqual((await type('run', '--fresh')).ran, ['prices PASS']);
});

traced('what a later commit does not reach is kept, and what it reaches runs', async (t) => {
	const { commit, open, type } = shop(t);
	await open();
	commit({ 'shop/prices.txt': 'good 2', 'shop/words.txt': 'good 2' });
	assert.deepEqual((await type('run')).ran.sort(), ['prices PASS', 'words PASS']);
	commit({ 'shop/words.txt': 'bad' });
	const run = await type('run');
	assert.equal(run.code, 1);
	assert.deepEqual(run.ran, ['words FAIL', 'words FAIL', 'words PASS'], 'here, alone, on the base');
	assert.match(run.text, /introduced by this change \(green or absent on the base\): words/);
	assert.deepEqual((await type('run')).ran.slice(0, 2), ['words FAIL', 'words FAIL']);
	commit({ 'notes/new.txt': 'it may be looked for' });
	assert.ok((await type('run')).ran.includes('prices PASS'), 'a new file gives up what was kept');
});

traced('a red the base has too stops nothing', async (t) => {
	const { commit, git, open, type } = shop(t);
	await open();
	git('update-ref', 'refs/remotes/origin/dev', commit({ 'shop/words.txt': 'bad' }));
	commit({ 'shop/words.txt': 'bad again' });
	const run = await type('run');
	assert.equal(run.code, 0);
	assert.match(run.text, /pre-existing \(also red on the base\): words/);
});

traced('a check the base does not have cannot blame it', async (t) => {
	const { commit, open, root, type } = shop(t);
	await open();
	const file = fs.readdirSync(root).find((name) => name.endsWith('.config.cjs'));
	const text = fs.readFileSync(path.join(root, file), 'utf8');
	commit({
		[file]: text.replace(
			'checks: [',
			"checks: [\n{ id: 'late', run: ['node', 'checks/late.cjs'] },"
		),
		'checks/late.cjs': 'process.exit(1);'
	});
	const run = await type('run');
	assert.equal(run.code, 1);
	assert.match(run.text, /introduced by this change \(green or absent on the base\): late/);
});

traced('a red of a first group stops the run before the others', async (t) => {
	const { commit, open, type } = shop(t);
	await open();
	commit({ 'shop/style.txt': 'bad', 'shop/prices.txt': 'bad' });
	const run = await type('run');
	assert.equal(run.code, 1);
	assert.ok(run.ran.length > 0 && run.ran.every((line) => line.startsWith('style ')));
	commit({ 'shop/style.txt': 'good', 'shop/look.css': 'x', 'shop/prices.txt': 'good' });
	assert.match((await type('plan')).text, /style: the look of the shop changed/);
});

traced('a check that reads more than its record says is red', async (t) => {
	const { commit, git, open, type } = shop(t);
	await open();
	const record = JSON.parse(git('show', 'HEAD:checks/record.json'));
	record.checks.words.scans = ['checks/words.cjs'];
	commit({
		'checks/record.json': JSON.stringify(record),
		'checks/words.cjs/../../notes/a.txt': 'x'
	});
	const run = await type('run', '--all');
	assert.equal(run.code, 1);
	assert.match(run.text, /words read files whose change would not run it:\n {6}shop\/words\.txt/);
});

test('a check nobody can judge ends the command with 2, never in silence', async (t) => {
	const { commit, git, type } = shop(t);
	git('update-ref', 'refs/remotes/origin/dev', 'HEAD');
	commit({ 'shop/logo.png': 'x' });
	for (const command of ['plan', 'run']) {
		const { code, said, warned } = await type(command);
		assert.deepEqual([code, said], [2, []], command);
		assert.match(warned[0], /what these checks read: prices, words, style\. Run: \w+ record$/);
	}
	assert.equal((await type('plan', '--all')).code, 0, 'all of them need no record');
});

traced('a check that does not pass leaves no result, and is observed again', async (t) => {
	const { commit, type } = shop(t);
	commit({ 'shop/words.txt': 'bad', 'shop/style.txt': 'bad' });
	const first = await type('record');
	assert.equal(first.code, 1);
	assert.equal(first.said[0], '3 check(s) to observe, 0 up to date.');
	assert.match(first.said[1], /nothing is kept for them: style, words\./);
	commit({ 'shop/words.txt': 'good', 'shop/style.txt': 'good' });
	const second = await type('record');
	assert.deepEqual([second.code, second.said], [0, ['2 check(s) to observe, 1 up to date.']]);
	assert.equal((await type('record', 'prices')).said[0], '1 check(s) to observe, 2 up to date.');
	assert.equal((await type('record', '--all')).said[0], '3 check(s) to observe, 0 up to date.');
});

traced('lots share the checks, one lot runs its own, and the times are kept', async (t) => {
	const { commit, open, root, type } = shop(t, {
		'checks/durations.json': JSON.stringify({ prices: 9, words: 5, gone: 3 })
	});
	await open();
	commit({ 'shop/prices.txt': 'good 2', 'shop/words.txt': 'good 2', 'shop/style.txt': 'good 2' });
	const lots = async (...words) => JSON.parse((await type('lots', ...words)).said[0]);
	assert.deepEqual(await lots('--count=2'), [
		{ lot: '1/2', seconds: 9, ids: ['prices'] },
		{ lot: '2/2', seconds: 6, ids: ['words', 'style'] }
	]);
	assert.equal((await lots('--count=5')).length, 3, 'an empty lot is no machine');
	const run = await type('run', '--lot=2/2', '--journals=out/times');
	assert.deepEqual([run.code, run.ran], [0, ['style PASS', 'words PASS']]);
	assert.equal(run.said[0], '3 changed file(s), 3 check(s) needed, 2 in lot 2/2.');
	const kept = await type('durations', 'out/times');
	assert.deepEqual(kept.said, ['2 check(s) timed, 3 kept in checks/durations.json.']);
	const times = JSON.parse(fs.readFileSync(path.join(root, 'checks/durations.json'), 'utf8'));
	assert.deepEqual(Object.keys(times), ['prices', 'style', 'words']);
	assert.equal(times.prices, 9, 'a check no journal timed keeps its time');
	assert.ok(times.words < 5);
	const wrong = [
		['lots'],
		['lots', '--count=0'],
		['lots', '--count=257'],
		['lots', '--count=two'],
		['run', '--lot=3/2'],
		['run', '--lot=1'],
		['run', '--lot=1/2/3'],
		['durations'],
		['durations', 'nowhere']
	];
	for (const words of wrong) assert.equal((await type(...words)).code, 2, words.join(' '));
});

test('a word nobody knows, a lost base or no configuration ends with 2', async (t) => {
	const { root, type } = shop(t);
	const wrong = [
		[],
		['walk'],
		['plan', 'prices'],
		['plan', '--fresh'],
		['plan', '--base'],
		['run', '--all=1'],
		['record', '-x']
	];
	for (const words of wrong) {
		const { code, warned } = await type(...words);
		assert.equal(code, 2, words.join(' '));
		assert.match(warned[0], /Usage: /);
	}
	assert.match((await type('record', 'lost')).warned[0], /No check is named lost\./);
	assert.match((await type('plan')).warned[0], /no history in common with origin\/dev/);
	const warned = [];
	assert.equal(
		await main(['plan'], { root: path.join(root, 'shop'), warn: (line) => warned.push(line) }),
		2
	);
	assert.match(warned[0], /^No \w+\.config\.cjs at /);
});
