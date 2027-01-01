// tools/test/tools-codegen/m-s/private-windows.test.cjs

/**
 * ==============================================================================
 * MODULE: Private Windows Data Generator Behavior Tests
 * DESCRIPTION:
 * A copy of the generator projects a fixture list into Lua and AHK. A list that would
 * record a private window, or break a script, is refused before anything is written.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const { makeTree } = require('../helpers/script-tree-native.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/metrics/codegen-private-windows.cjs`;
const SOURCE = `${repoPath('{metrics}')}/catalog/common/private_windows.json`;
const LUA = `${repoPath('{metrics}')}/_generated/view/private_window_data.lua`;
const AHK = `${repoPath('{ergoptia.windows}')}/_generated/private_windows.ahk`;

function plant(t, texts, tabs = ['New Incognito Tab'], limits = {}) {
	const tree = makeTree(t, [SCRIPT]);
	tree.write(
		SOURCE,
		JSON.stringify({
			markers: texts.map((text) => ({ text })),
			new_tabs: tabs.map((text) => ({ text })),
			direction_marks: ['200E', '202B'],
			max_titles: 3,
			...limits
		})
	);
	for (const output of [LUA, AHK]) tree.write(output, 'old');
	return tree;
}

test('projects the words into both languages, in their order', (t) => {
	const tree = plant(t, ['Navigation privée', '隐私浏览']);
	const run = tree.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	assert.ok(tree.read(LUA).endsWith('return {\n\t"Navigation privée",\n\t"隐私浏览",\n}\n'));
	const ahk = tree.read(AHK);
	assert.ok(ahk.startsWith('\uFEFF'), 'AutoHotkey reads the words as UTF-8 only with the mark');
	assert.ok(ahk.includes('[\n\t\t"Navigation privée",\n\t\t"隐私浏览"\n\t]'));
	assert.ok(
		ahk.includes('PrivateWindowNewTabs() {\n\tstatic Texts := [\n\t\t"New Incognito Tab"\n\t]')
	);
	assert.ok(ahk.includes('PrivateWindowMaxTitles() => 3\n'));
	assert.equal(tree.run(SCRIPT, ['--check']).status, 0);
});

for (const [why, limits, message] of [
	['a mark that is no code', { direction_marks: ['LRM'] }, 'Invalid direction mark: LRM'],
	['no number of titles', { max_titles: 0 }, 'max_titles is no count of titles']
])
	test(`refuses ${why} without writing`, (t) => {
		const tree = plant(t, ['Incognito'], ['Tab'], limits);
		const run = tree.run(SCRIPT);
		assert.equal(run.status, 1);
		assert.ok(run.stderr.includes(message), run.stderr);
		for (const output of [LUA, AHK]) assert.equal(tree.read(output), 'old');
	});

test('a blank tab whose title holds quotes is written without them', (t) => {
	const tree = plant(t, ['Incognito'], ['صفحة "علامة"']);
	assert.equal(tree.run(SCRIPT).status, 0);
	assert.ok(tree.read(AHK).includes('\t\t"صفحة علامة"\n'));
});

test('--check names the stale file and leaves it alone', (t) => {
	const tree = plant(t, ['Incognito']);
	tree.run(SCRIPT);
	tree.write(AHK, 'stale');
	const run = tree.run(SCRIPT, ['--check']);
	assert.equal(run.status, 1);
	assert.equal(run.stderr, `Stale private window data: ${AHK}.\n`);
	assert.equal(tree.read(AHK), 'stale');
});

for (const [why, texts, message, tabs] of [
	['an empty list', [], 'No private window marker'],
	['a word listed twice', ['Incognito', 'Incognito'], 'listed twice'],
	['an empty word, which every title holds', [''], 'Invalid private window marker'],
	['a word with a space around it', [' Incognito'], 'Invalid private window marker'],
	['a quote', ['a"b'], 'Invalid private window marker'],
	['a backtick', ['a`b'], 'Invalid private window marker'],
	['a list without a blank tab', ['Incognito'], 'No private window marker', []],
	['a blank tab listed twice', ['Incognito'], 'listed twice', ['Tab', 'Tab']],
	['a blank tab with a backtick', ['Incognito'], 'Invalid private window marker', ['a`b']]
])
	test(`refuses ${why} without writing`, (t) => {
		const tree = plant(t, texts, tabs);
		const run = tree.run(SCRIPT);
		assert.equal(run.status, 1);
		assert.ok(run.stderr.includes(message), run.stderr);
		for (const output of [LUA, AHK]) assert.equal(tree.read(output), 'old');
	});
