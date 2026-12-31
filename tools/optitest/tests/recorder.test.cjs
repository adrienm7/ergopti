// tests/recorder.test.cjs

/** Holds what the record of a repository says after its checks were observed. */
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const Observer = require('../src/observer.cjs');
const { FILE } = require('../src/config.cjs');
const { NAME } = require('../src/identity.cjs');
const { openSession } = require('../src/session.cjs');
const { shop } = require('./helpers/shop.cjs');

/** A shop whose checks are said to read some files, and what records them. */
function recorded(t, found, files) {
	const repo = shop(t, files);
	const asked = [];
	t.mock.method(Observer, 'observe', async ({ args }, options) => {
		asked.push([args[0], options]);
		return { passed: true, isWhole: true, files: [], ...found[path.basename(args[0], '.cjs')] };
	});
	delete require.cache[require.resolve('../src/recorder.cjs')];
	const { recordChecks } = require('../src/recorder.cjs');
	const record = async (options = {}) => {
		const said = [];
		asked.length = 0;
		const red = await recordChecks(openSession(repo.root), {
			say: (line) => said.push(line),
			...options
		});
		const { root } = repo;
		const text = fs.readFileSync(openSession(root).recordFile, 'utf8');
		const names = asked.map(([file]) => path.basename(file, '.cjs')).sort();
		return { red, said, names, record: JSON.parse(text) };
	};
	return { ...repo, asked, record };
}

test('a record says what each check read, in order, and who wrote it', async (t) => {
	const found = {
		words: { files: ['shop/words.txt', 'gone.txt', 'checks/words.cjs'] },
		prices: { files: ['shop/prices.txt'] }
	};
	const { asked, record, root } = recorded(t, found);
	const first = await record();
	assert.deepEqual(first.red, []);
	assert.deepEqual(first.said, ['3 check(s) to observe, 0 up to date.']);
	assert.equal(
		first.record.description,
		`Written by ${NAME} record: the files and folders each check reads, observed by running it. Do not edit by hand.`
	);
	const { checks } = first.record;
	assert.deepEqual(Object.keys(checks), ['prices', 'style', 'words']);
	assert.deepEqual(checks.words.scans, ['checks/words.cjs', 'shop/words.txt']);
	assert.equal(Object.hasOwn(checks.words, 'partial'), false);
	assert.deepEqual(
		asked.map(([, { timeoutMs, root: at }]) => [timeoutMs, at]),
		Array(3).fill([1200000, root])
	);
	assert.deepEqual((await record()).names, [], 'nothing is old');
	assert.deepEqual((await record({ ids: ['style'] })).names, ['style']);
	assert.deepEqual((await record({ all: true })).names, ['prices', 'style', 'words']);
});

test('what nobody saw whole is marked, and keeps what was known', async (t) => {
	const found = { words: { files: ['shop/words.txt'] } };
	const { record } = recorded(t, found);
	await record();
	found.words = { isWhole: false, files: ['notes/one.txt'] };
	const { words } = (await record({ ids: ['words'] })).record.checks;
	assert.equal(words.partial, true);
	assert.deepEqual(words.scans, ['notes/one.txt', 'shop/words.txt']);
	found.words = { files: ['notes/one.txt'] };
	const whole = (await record({ ids: ['words'] })).record.checks.words;
	assert.deepEqual([whole.partial, whole.scans], [undefined, ['notes/one.txt']]);
	found.style = { isWhole: false, files: [] };
	const { style } = (await record({ ids: ['style'] })).record.checks;
	assert.deepEqual([style.partial, style.scans], [true, []]);
});

test('a check that did not pass is named, and is old', async (t) => {
	const found = { words: { passed: false, isWhole: false }, prices: { passed: false } };
	const { record } = recorded(t, found);
	const first = await record();
	assert.deepEqual(first.red, ['prices', 'words']);
	assert.equal(first.record.checks.words.source, null);
	assert.deepEqual((await record()).names, ['prices', 'words']);
});

test('a new kind of file in a folder makes old the check that lists it', async (t) => {
	const lists = "require('fs').readdirSync('notes').filter((name) => name.endsWith('.md'));";
	const { commit, record } = recorded(t, {}, { 'checks/words.cjs': lists });
	await record();
	commit({ 'notes/three.txt': 'x' });
	assert.deepEqual((await record()).names, []);
	commit({ 'notes/three.md': 'x' });
	assert.deepEqual((await record()).names, ['words']);
});

test('a check that reads a whole folder is old once the folder is gone', async (t) => {
	const files = ['shop/prices.txt', 'shop/style.txt', 'shop/words.txt'];
	const { git, record } = recorded(t, { words: { files } });
	const { checks } = (await record()).record;
	assert.deepEqual(checks.words.scans, ['shop/*.txt']);
	assert.deepEqual((await record()).names, []);
	git('rm', '-r', '--quiet', 'shop');
	assert.deepEqual((await record()).names, ['words']);
});

test('the record goes in a folder that does not exist yet', async (t) => {
	const { record } = recorded(
		t,
		{},
		{
			[FILE]:
				"module.exports = { base: 'origin/dev', record: 'new/deep/r.json', checks: [{ id: 'a', run: ['node', 'checks/style.cjs'] }] };"
		}
	);
	assert.deepEqual(Object.keys((await record()).record.checks), ['a']);
});
