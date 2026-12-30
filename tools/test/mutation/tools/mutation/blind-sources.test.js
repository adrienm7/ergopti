// tools/test/mutation/tools/mutation/blind-sources.test.js

/**
 * ==============================================================================
 * MODULE: The Warning Of A Configuration That Misses Its Tests
 * DESCRIPTION:
 * A source whose tests moved away gives survivors that are none: the run names it
 * first. One a selected test names, or no test at all, is not worth a word.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import { blindSources, blindWarning } from '../../../../mutation/blind-sources.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { write } from '../mutation-lanes/lib/repository.js';

const { expand } = repoPaths;
const LINUX = expand('{ergoptia.linux}');
const WINDOWS = expand('{ergoptia.windows}');
const KEPT = `${expand('{packages}')}/features/speech/tests/linux/unit/engine/test_kept.lua`;
const unit = (name) => `${LINUX}/tests/unit/test_${name}.lua`;

/** What is found over these tests, for these sources and a selection. */
function found(tests, sources, selects = () => false, { lane = 'linux', ask = blindSources } = {}) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-blind-'));
	try {
		write(root, tests);
		return ask({
			targets: [
				{ lane, tests: selects },
				{ lane: 'node', tests: () => true }
			],
			mutants: sources.flatMap((file) => [
				{ file, lanes: [lane] },
				{ file, lanes: [lane, 'node'] }
			]),
			files: Object.keys(tests),
			root
		});
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

const SOURCE = `${LINUX}/voice/speak.lua`;
const blind = (tests) => [{ lane: 'linux', file: SOURCE, tests }];

test('a source only tests left out name is found, whatever the name’s form', () => {
	const forms = [
		'require("voice.speak")',
		"local text = 'x'; require('driver.voice.speak').say()",
		'loadfile("./driver/voice/speak.lua")',
		'loadfile("..\\\\voice\\\\speak.lua")',
		'-- voice/speak'
	];
	for (const form of forms)
		assert.deepEqual(found({ [unit('a')]: form }, [SOURCE]), blind([unit('a')]), form);
	for (const other of [
		'require("speak")',
		'require("other.speak")',
		'require("voice.speaker")',
		'require("voi.cespeak")',
		''
	])
		assert.deepEqual(found({ [unit('a')]: other }, [SOURCE]), [], other);
});

test('the folder of a module that opens with « init » is its name', () => {
	const source = `${LINUX}/deep/voice/init.lua`;
	assert.equal(found({ [unit('a')]: 'require("deep.voice")' }, [source]).length, 1);
	assert.equal(found({ [unit('a')]: 'loadfile("deep/voice/init.lua")' }, [source]).length, 1);
	assert.equal(found({ [unit('a')]: 'require("voice.init")' }, [source]).length, 0);
});

test('one selected test that names it is enough', () => {
	const tests = {
		[unit('a')]: 'require("voice.speak")',
		[unit('b')]: 'require("voice.speak")',
		[unit('c')]: ''
	};
	assert.deepEqual(
		found(tests, [SOURCE], (file) => file === unit('b')),
		[]
	);
	assert.deepEqual(
		found(tests, [SOURCE], (file) => file === unit('c')),
		blind([unit('a'), unit('b')])
	);
});

test('the tests a module keeps count, those of no unit suite do not', () => {
	const naming = 'require("voice.speak")';
	assert.deepEqual(found({ [KEPT]: naming }, [SOURCE]), blind([KEPT]));
	for (const file of [
		`${LINUX}/tests/unit/world.lua`,
		`${LINUX}/tests/meta/test_a.lua`,
		`${WINDOWS}/tests/unit/a.ahk`,
		'test_a.lua'
	])
		assert.deepEqual(found({ [file]: naming }, [SOURCE]), [], file);
});

test('a Windows source is named by its file', () => {
	const source = `${WINDOWS}/voice/speak.ahk`;
	const file = `${WINDOWS}/tests/unit/a.ahk`;
	const tests = { [file]: 'ReadDriver("..\\voice\\speak.ahk")' };
	assert.deepEqual(found(tests, [source], undefined, { lane: 'windows' }), [
		{ lane: 'windows', file: source, tests: [file] }
	]);
});

test('each lane answers for its own sources and tests', () => {
	const tests = { [unit('a')]: 'require("voice.speak")' };
	assert.deepEqual(found(tests, [SOURCE], undefined, { lane: 'macos' }), []);
	assert.deepEqual(found(tests, [SOURCE], undefined, { lane: 'python' }), []);
});

test('a test outside the suite of a lane says nothing of its sources', () => {
	const source = `${WINDOWS}/voice/speak.ahk`;
	const tests = { [`${WINDOWS}/tests/meta/a.ahk`]: 'ReadDriver("..\\voice\\speak.ahk")' };
	assert.deepEqual(found(tests, [source], undefined, { lane: 'windows' }), []);
});

test('no test is read for a lane that has nothing to judge', () => {
	const files = [unit('gone')];
	assert.deepEqual(blindSources({ targets: [], mutants: [], files, root: os.tmpdir() }), []);
});

test('the run says how many, which, and a test to select, or nothing', () => {
	const tests = { [unit('a')]: 'require("voice.speak")', [unit('b')]: 'require("voice.speak")' };
	assert.deepEqual(found(tests, [SOURCE], undefined, { ask: blindWarning }), [
		'WARNING: 1 mutated sources are named by unit tests that this configuration does not select; ' +
			'their survivors may be false. Widen its « tests »:',
		`  linux: ${SOURCE} (2, such as ${unit('a')})`
	]);
	assert.deepEqual(
		found(tests, [SOURCE], () => true, { ask: blindWarning }),
		[]
	);
});
