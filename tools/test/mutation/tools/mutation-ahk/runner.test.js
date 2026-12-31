// tools/test/mutation/tools/mutation-ahk/runner.test.js

/**
 * ==============================================================================
 * MODULE: The Files A Trimmed Runner Keeps
 * DESCRIPTION:
 * A runner holds the tests asked for, what they need, and the driver. One helper
 * short and it does not load; one file too many and each process costs more.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { openRunner } from '../../../../mutation/ahk-runner.cjs';
import { END, inSuite } from './lib/suite.js';

const TEST = 'unit/test_a.ahk';
const FRAMEWORK = ['Test(Name, Callback) {', '}', 'Assert(Value) {', '}'];

/** The files of a suite whose runner includes the framework, the driver and these tests. */
const suite = (files, more = []) => ({
	'run_all.ahk': [
		'#Include framework.ahk',
		'#Include ../code.ahk',
		...Object.keys(files)
			.filter((file) => file.startsWith('unit/'))
			.map((file) => `#Include ${file}`),
		...more,
		END,
		'RunTests()'
	],
	'framework.ahk': FRAMEWORK,
	'../code.ahk': ['global SPEED := 0', 'Load(Then) {', '}'],
	...files
});

/** The files a runner of the first test alone includes, beside the framework and the driver. */
const kept = (files, selected = [TEST]) =>
	inSuite(suite(files), (tests) =>
		[
			...openRunner(tests)
				.write(selected)
				.matchAll(/^#Include (.*)$/gm)
		]
			.map(([, file]) => file)
			.filter((file) => !['framework.ahk', '../code.ahk'].includes(file))
	);

const A = 'Test("a", () => 1)\n';

test('a test file that sets the driver up as it loads stays beside every other', async () => {
	const beside = async (...lines) =>
		(await kept({ [TEST]: A, 'unit/test_b.ahk': lines })).includes('unit/test_b.ahk');
	assert.ok(await beside('Load(1)'), 'it calls the driver');
	assert.ok(await beside('SPEED := 4'), 'it sets a variable of the driver');
	assert.ok(!(await beside('Test("b", () => 1)', 'Assert(1)')), 'the framework is no driver');
	assert.ok(!(await beside('Load(Then) {', '}')), 'its own function is no call');
	assert.ok(!(await beside('B() {', '\tSPEED := 4', '\tLoad(1)', '}')), 'nothing runs at load');
});

test('a helper comes with the test that calls it, however the two call each other', async () => {
	const files = {
		[TEST]: ['Test("a", () => Help(Other))', 'Own() => 1'],
		'unit/test_help.ahk': ['Help(X) => Own()'],
		'unit/test_other.ahk': ['Other() => 1', 'Test("o", () => 1)'],
		'unit/test_left.ahk': ['Left() => 1']
	};
	assert.deepEqual(await kept(files), [TEST, 'unit/test_help.ahk', 'unit/test_other.ahk']);
});

test('the first test file that defines a name is the one brought for it', async () => {
	const files = {
		[TEST]: 'Test("a", () => STORE)\n',
		'unit/test_b.ahk': 'global STORE := 1\n',
		'unit/test_c.ahk': 'global STORE := 1\n'
	};
	assert.deepEqual(await kept(files), [TEST, 'unit/test_b.ahk']);
});

test('a test file the driver only mentions is not kept for every runner', async () => {
	const files = (body) => ({
		'../code.ahk': ['Load(Then) {', `\treturn ${body}`, '}'],
		[TEST]: A,
		'unit/test_b.ahk': 'Double() {\n}\n'
	});
	assert.deepEqual(await kept(files('Double')), [TEST]);
	assert.deepEqual(await kept(files('Double()')), [TEST, 'unit/test_b.ahk']);
});

test('a key named like a keyword brings no other test', async () => {
	const files = {
		[TEST]: 'Test("a", () => {Name: 1})\n',
		'unit/test_b.ahk': 'Test("b", () => {Class: 1})\n'
	};
	assert.deepEqual(await kept(files), [TEST]);
});

test('a name the runner itself defines brings no other test', async () => {
	await inSuite(
		suite({ [TEST]: 'Test("a", () => Started())\n', 'unit/test_b.ahk': A }, ['Started() => 1']),
		(tests) => {
			const text = openRunner(tests).write([TEST]);
			assert.ok(!text.includes('test_b.ahk'), text);
			assert.ok(!text.includes('#Include run_all.ahk'), text);
		}
	);
});

test('a test file brings the test file it includes', async () => {
	const files = {
		[TEST]: '#Include deep/test_part.ahk\nTest("a", () => 1)\n',
		'unit/deep/test_part.ahk': '#Include ../test_a.ahk\nTest("p", () => 1)\n'
	};
	assert.deepEqual(await kept(files), [TEST, 'unit/deep/test_part.ahk'], 'in a circle, once');
});

test('left-out tests that include each other hand over each source once', async () => {
	const files = {
		[TEST]: A,
		'core/one.ahk': 'One() => 1\n',
		'core/two.ahk': 'Two() => 1\n',
		'unit/test_b.ahk': [
			'#Include test_c.ahk',
			'#Include ../core/one.ahk',
			'#Include ../core/two.ahk'
		],
		'unit/test_c.ahk': ['#Include test_b.ahk', '#Include ../core/one.ahk']
	};
	const each = ['core/one.ahk', 'core/two.ahk'];
	assert.deepEqual(
		await kept(files),
		[TEST, ...each, ...each],
		'once for each of the two left out'
	);
});

test('the rest of the runner stays as it is written', async () => {
	const files = suite({ [TEST]: A }, [
		'#Include "%A_ScriptDir%\\core\\one.ahk" ; quoted',
		'#Include core'
	]);
	await inSuite({ ...files, 'core/one.ahk': '' }, (tests) => {
		const text = openRunner(tests).write([TEST]);
		assert.ok(
			text.includes('#Include "%A_ScriptDir%\\core\\one.ahk" ; quoted\n#Include core\n'),
			text
		);
		assert.ok(text.endsWith(`${END}\nRunTests()\n`), text);
	});
});

test('a runner that no longer marks the end of its tests is refused', async () => {
	await inSuite({ 'run_all.ahk': `#Include ${TEST}\nRunTests()\n`, [TEST]: A }, (tests) =>
		assert.throws(() => openRunner(tests).write([TEST]), {
			message: 'run_all.ahk: the end of its tests is not marked'
		})
	);
});

test('the runner still says which tests a module keeps', async () => {
	await inSuite(
		suite({ [TEST]: A, 'support/module_tests.ahk': 'IsModuleTest(File) => false\n' }, [
			'#Include support/module_tests.ahk'
		]),
		(tests) => assert.match(openRunner(tests).write([TEST]), /^IsModuleTest\(\*\) => true$/m)
	);
});

test('a kill depends on the data of the fixtures and the support, however deep', async () => {
	const over = (files) =>
		inSuite(suite({ [TEST]: 'Test("a", () => Read("data.txt"))\n', ...files }), (tests) =>
			openRunner(tests).killStates().state(TEST)
		);
	for (const folder of ['fixtures', 'support', 'fixtures/deep'])
		assert.notEqual(
			await over({ [`${folder}/data.txt`]: 'one' }),
			await over({ [`${folder}/data.txt`]: 'two' }),
			folder
		);
	assert.equal(await over({ 'other/data.txt': 'one' }), await over({ 'other/data.txt': 'two' }));
});

test('a test file tells the fixtures it names, itself or through the one it brings', async () => {
	const over = (files) =>
		inSuite(suite({ [TEST]: 'Test("a", () => Read("data.txt"))\n', ...files }), (tests) =>
			openRunner(tests).fixtures()(TEST)
		);
	const named = await over({ 'fixtures/data.txt': 'one' });
	assert.notEqual(named, '');
	assert.notEqual(await over({ 'fixtures/data.txt': 'two' }), named);
	assert.equal(await over({ 'other/data.txt': 'one' }), '');
	const brought = {
		[TEST]: 'Test("a", () => Helper())\n',
		'unit/test_helper.ahk': 'Helper() => Read("data.txt")\n',
		'fixtures/data.txt': 'one'
	};
	const included = '#Include unit/test_helper.ahk';
	const through = await inSuite(suite(brought, [included]), (tests) =>
		openRunner(tests).fixtures()(TEST)
	);
	assert.equal(through, named);
});

test('what a file beside every test names counts for that file alone', async () => {
	const over = (text, file) =>
		inSuite(
			suite({
				[TEST]: A,
				'unit/test_kept.ahk': 'Load(Read("data.txt"))\n',
				'fixtures/data.txt': text
			}),
			(tests) => openRunner(tests).fixtures()(file)
		);
	assert.equal(await over('one', TEST), '', 'the state of every test counts it already');
	const kept = await over('one', 'unit/test_kept.ahk');
	assert.notEqual(kept, '');
	assert.notEqual(await over('two', 'unit/test_kept.ahk'), kept);
});
