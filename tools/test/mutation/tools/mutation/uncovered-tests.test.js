// tools/test/mutation/tools/mutation/uncovered-tests.test.js

/**
 * ==============================================================================
 * MODULE: The Refusal Of A Configuration That Leaves Its Tests Out
 * DESCRIPTION:
 * A configuration whose globs no longer reach the tests of what it mutates is
 * named with one of these tests. What it leaves out on purpose, and a name that
 * proves nothing, are not.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { readTests, uncoveredTests } from '../../../../mutation/uncovered-tests.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

const { expand } = repoPaths;
const LINUX = expand('{ergoptia.linux}');
const SHARED = expand('{ergoptia.shared}');
const WINDOWS = expand('{ergoptia.windows}');
const PACKAGE = `${expand('{packages}')}/features/voice`;
const SPEAK = `${LINUX}/voice/engine/speak.lua`;
const unit = (name) => `${LINUX}/tests/unit/test_${name}.lua`;

/** What is left out over these files, when only the tests SELECTS names run. */
function left(files, mutate, selects = () => false, lane = 'linux') {
	const reads = [];
	const known = readTests(Object.keys(files), (file) => {
		reads.push(file);
		return files[file];
	});
	const targets = [
		{ lane, mutate: (file) => [mutate].flat().includes(file), tests: selects },
		{ lane: 'node', mutate: () => true, tests: () => true }
	];
	const lines = uncoveredTests({ targets }, known);
	return { lines, reads };
}

const named = (source, by, lane = 'linux') => [
	`${lane}: no selected test names ${source}, as ${by} does`
];

test('a source whose tests are all left out is named with one of them', () => {
	const files = { [SPEAK]: '', [unit('a')]: 'x', [unit('b')]: 'require("voice.engine.speak")' };
	assert.deepEqual(left(files, SPEAK).lines, named(SPEAK, unit('b')));
	assert.deepEqual(left(files, SPEAK, (file) => file === unit('a')).lines, named(SPEAK, unit('b')));
	assert.deepEqual(left(files, SPEAK, (file) => file === unit('b')).lines, []);
	assert.deepEqual(left(files, unit('a')).lines, [], 'a source nothing names');
});

test('every form of a name counts, once it says its module', () => {
	for (const form of [
		"x(1) require('driver.voice.engine.speak').say()",
		'loadfile("./driver/voice/engine/speak.lua")',
		'loadfile("/opt/share/driver/voice/engine/speak.lua")',
		'loadfile("..\\\\voice\\\\engine\\\\speak.lua")',
		'-- voice/engine/speak'
	])
		assert.deepEqual(
			left({ [SPEAK]: '', [unit('a')]: form }, SPEAK).lines,
			named(SPEAK, unit('a')),
			form
		);
	for (const other of [
		'require("engine.speak")',
		'require("speak")',
		'require("other.engine.speak")',
		'require("voice.engine.speaker")',
		'require("voice.other.speak")',
		'require("voice.engines.peak")'
	])
		assert.deepEqual(left({ [SPEAK]: '', [unit('a')]: other }, SPEAK).lines, [], other);
});

test('the module nearest to the end of a name is its own', () => {
	const other = `${LINUX}/metrics/engine/speak.lua`;
	const files = { [SPEAK]: '', [other]: '', [unit('a')]: 'require("voice.metrics.engine.speak")' };
	assert.deepEqual(left(files, [SPEAK, other]).lines, named(other, unit('a')));
});

test('a selected test that names it without its module is enough', () => {
	const files = {
		[SPEAK]: '',
		[unit('a')]: 'require("voice.engine.speak")',
		[unit('b')]: 'require("engine.speak")'
	};
	assert.deepEqual(left(files, SPEAK, (file) => file === unit('b')).lines, []);
});

test('the folder of a module that opens with « init » is its name', () => {
	const source = `${LINUX}/voice/engine/deep/init.lua`;
	const files = { [source]: '', [unit('a')]: 'require("voice.engine.deep")' };
	assert.deepEqual(left(files, source).lines, named(source, unit('a')));
});

test('a package source is known by the place of its mount', () => {
	const source = `${PACKAGE}/src/common/owner.lua`;
	const mount = `${SHARED}/shortcuts/engine/speech/owner.lua`;
	const naming = { [unit('a')]: 'require("shortcuts.engine.speech.owner")' };
	assert.deepEqual(
		left({ [source]: 'x', [mount]: 'x', ...naming }, source).lines,
		named(source, unit('a'))
	);
	assert.deepEqual(
		left({ [source]: 'x', [mount]: 'y', ...naming }, source).lines,
		[],
		'another file of that name'
	);
	assert.deepEqual(
		left({ [source]: 'x', ...naming }, source).lines,
		[],
		'a source no driver loads'
	);
});

test('a package loses its tests as a whole, never for a part', () => {
	const source = `${PACKAGE}/src/linux/engine/speak.lua`;
	const beside = (lane, name) => `${PACKAGE}/tests/${lane}/unit/engine/test_${name}.lua`;
	const files = {
		[source]: '',
		[beside('linux', 'a')]: '',
		[beside('linux', 'b')]: '',
		[beside('macos', 'c')]: '',
		[`${PACKAGE}/tests/linux/unit/engine/world.lua`]: '',
		[`${PACKAGE}-two/tests/linux/unit/engine/test_d.lua`]: ''
	};
	assert.deepEqual(left(files, source).lines, [
		`linux: none of the 2 tests of ${PACKAGE} is selected`
	]);
	assert.deepEqual(left(files, source, (file) => file === beside('linux', 'b')).lines, []);
	assert.deepEqual(
		left({ [source]: '', [beside('linux', 'a')]: '' }, source).lines,
		[`linux: none of the 1 tests of ${PACKAGE} is selected`],
		'its only test'
	);
	assert.deepEqual(
		left(files, [source, SPEAK], undefined, 'windows').lines,
		[],
		'no test of this system'
	);
	assert.deepEqual(
		left(files, beside('linux', 'a')).lines,
		[],
		'a test is no source of its package'
	);
});

test('a Windows source is named by its file', () => {
	const source = `${WINDOWS}/voice/engine/speak.ahk`;
	const by = `${WINDOWS}/tests/unit/test_a.ahk`;
	const files = { [source]: '', [by]: '#Include ..\\voice\\engine\\speak.ahk' };
	assert.deepEqual(left(files, source, undefined, 'windows').lines, named(source, by, 'windows'));
	assert.deepEqual(left(files, source).lines, [], 'the Windows tests answer for Windows alone');
});

test('only the unit tests of a driver are read, each once', () => {
	const naming = 'require("voice.engine.speak")';
	const files = {
		[SPEAK]: '',
		[`${LINUX}/tests/unit/world.lua`]: naming,
		[`${LINUX}/tests/meta/test_a.lua`]: naming,
		[`${LINUX}/tests/unit/test_a.txt`]: naming,
		'test_a.lua': naming,
		[unit('b')]: naming
	};
	const { lines, reads } = left(files, SPEAK);
	assert.deepEqual(lines, named(SPEAK, unit('b')));
	assert.deepEqual(reads, [unit('b')]);
});

test('a configuration without a driver lane leaves nothing out', () => {
	const files = { [SPEAK]: '', [unit('a')]: 'require("voice.engine.speak")' };
	assert.deepEqual(left(files, SPEAK, undefined, 'python').lines, []);
});
