// tests/cli_words.test.cjs

/** Holds what each command says when it is typed wrong, and what it prints and returns. */
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { main } = require('../src/cli.cjs');
const { FILE } = require('../src/config.cjs');
const { NAME } = require('../src/identity.cjs');
const { shop } = require('./helpers/shop.cjs');
const { temporaryFolder } = require('./helpers/temporary_folder.cjs');

const USAGE = `Usage: ${NAME} <command>
  plan   [--base=<branch>] [--all]            say which checks the change needs, and why
  run    [--base=<branch>] [--all] [--fresh]  run them, but for what already passed
         [--lot=<n>/<count>] [--journals=<folder>]
  lots   --count=<count> [--base=<branch>] [--all]
                                              share them between machines, as JSON
  record [--all] [<check> ...]                observe the checks whose record is old
  durations <folder> ...                      keep how long the checks of these journals took`;

/** A shop whose change is one file, and a base to compare with. */
function changed(t, files) {
	const repo = shop(t, files);
	repo.git('update-ref', 'refs/remotes/origin/dev', 'HEAD');
	repo.commit({ 'shop/words.txt': 'good 1' });
	const refused = async (...words) => {
		const { code, said, warned } = await repo.type(...words);
		assert.deepEqual([code, said, warned.length], [2, [], 1], words.join(' '));
		return warned[0];
	};
	return { ...repo, refused };
}

test('what is typed wrong is told with the usage', async (t) => {
	const { refused } = changed(t);
	assert.equal(await refused(), USAGE);
	assert.equal(await refused('walk'), USAGE);
	assert.equal(await refused('plan', '--fresh'), `plan does not take "--fresh".\n${USAGE}`);
	assert.equal(await refused('durations', '--all'), `durations does not take "--all".\n${USAGE}`);
	assert.equal(await refused('lots'), `lots needs --count.\n${USAGE}`);
	assert.equal(await refused('durations'), `durations needs a folder.\n${USAGE}`);
});

test('a number out of its bounds is told with them', async (t) => {
	const { refused } = changed(t);
	const lot = '--lot must be a number and a count, such as 1/4.';
	for (const [words, said] of [
		[['lots', '--all', '--count=0'], '--count must be between 1 and 256.'],
		[['lots', '--all', '--count=257'], '--count must be between 1 and 256.'],
		[['lots', '--all', '--count=1.5'], '--count must be between 1 and 256.'],
		[['run', '--all', '--lot=1/257'], '--lot must be between 1 and 256.'],
		[['run', '--all', '--lot=0/2'], '--lot must be between 1 and 2.'],
		[['run', '--all', '--lot=3/2'], '--lot must be between 1 and 2.'],
		[['run', '--all', '--lot=1'], lot],
		[['run', '--all', '--lot=1/2/3'], lot]
	])
		assert.equal(await refused(...words), said, words.join(' '));
});

test('each command takes its options, and says what it did', async (t) => {
	const { type } = changed(t);
	const plan = await type('plan', '--all', '--base=HEAD');
	assert.deepEqual(
		[plan.code, plan.said],
		[
			0,
			[
				'0 changed file(s), 3 check(s) to run.',
				...['prices', 'words', 'style'].map((id) => `  ${id}: all were asked for`)
			]
		]
	);
	const lots = await type('lots', '--all', '--base=HEAD', '--count=1');
	assert.deepEqual(
		[lots.code, JSON.parse(lots.said[0])],
		[0, [{ lot: '1/1', seconds: 3, ids: ['prices', 'style', 'words'] }]]
	);
	const share = await type('run', '--all', '--base=HEAD', '--lot=1/1');
	assert.equal(share.said[0], '0 changed file(s), 3 check(s) needed, 3 in lot 1/1.');
	assert.equal(
		(await type('run', '--all', '--base=HEAD')).said[0],
		'0 changed file(s), 3 check(s) needed.'
	);
});

test('one check nobody can judge is enough to stop', async (t) => {
	const { git, refused, root } = changed(t);
	const { openSession } = require('../src/session.cjs');
	const { sourceHash } = require('../src/selection.cjs');
	const { configuration, sourcesOf } = openSession(root);
	const checks = Object.fromEntries(
		configuration.checks.map((one) => [one.id, { source: sourceHash(sourcesOf(one)), scans: [] }])
	);
	delete checks.words;
	fs.writeFileSync(path.join(root, 'checks/record.json'), JSON.stringify({ known: [], checks }));
	git('add', 'checks/record.json');
	assert.equal(
		await refused('plan'),
		`No valid record says what these checks read: words. Run: ${NAME} record`
	);
});

test('a name nobody knows, and a folder that is not there, are told', async (t) => {
	const { refused } = changed(t);
	assert.equal(await refused('record', 'lost', 'prices', 'gone'), 'No check is named lost, gone.');
	assert.equal(await refused('durations', 'shop', 'lost', 'gone'), 'No folder lost, gone.');
	assert.equal(await refused('durations', 'lost'), 'No folder lost.');
	const config =
		"module.exports = { base: 'origin/dev', record: 'r.json', checks: [{ id: 'a', run: ['node', 'a.cjs'] }] };";
	const bare = changed(t, { [FILE]: config });
	assert.equal(
		await bare.refused('durations', 'shop'),
		'The configuration names no file of "durations".'
	);
});

test('the durations go in a folder that does not exist yet', async (t) => {
	const config =
		"module.exports = { base: 'origin/dev', record: 'r.json', durations: 'new/deep/d.json', checks: [{ id: 'a', run: ['node', 'a.cjs'] }] };";
	const { root, type } = changed(t, { [FILE]: config });
	const { code, said } = await type('durations', 'shop');
	assert.deepEqual([code, said], [0, ['0 check(s) timed, 0 kept in new/deep/d.json.']]);
	assert.equal(fs.readFileSync(path.join(root, 'new/deep/d.json'), 'utf8'), '{}\n');
});

test('what the tool did not foresee is told with its place', async (t) => {
	const root = temporaryFolder(t, 'no-git');
	fs.writeFileSync(
		path.join(root, FILE),
		"module.exports = { base: 'origin/dev', record: 'r.json', checks: [{ id: 'a', run: ['node', 'a.cjs'] }] };"
	);
	const warned = [];
	assert.equal(await main(['plan'], { root, warn: (line) => warned.push(line) }), 2);
	assert.match(warned[0], /\n {4}at /);
});
