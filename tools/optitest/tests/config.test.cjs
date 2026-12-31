// tests/config.test.cjs

/**
 * ==============================================================================
 * MODULE: Configuration Tests
 * DESCRIPTION:
 * Holds what a configuration gives the tool, and that each fault is said.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { ConfigurationError, FILE, readConfiguration } = require('../src/config.cjs');

const RUN = ['node', 'a.cjs'];
const LEAST = { base: 'origin/main', record: 'record.json', checks: [{ id: 'a', run: RUN }] };

/** The faults a configuration is refused for. */
function faults(more) {
	let lines = [];
	assert.throws(
		() => readConfiguration({ ...LEAST, ...more }),
		(error) => {
			assert.ok(error instanceof ConfigurationError);
			const [title, ...rest] = error.message.split('\n');
			assert.equal(title, `${FILE} is wrong:`);
			lines = rest.map((line) => line.replace(/^ {2}- /, ''));
			return true;
		}
	);
	return lines;
}

test('a check gets what it does not say, and keeps what it says', () => {
	const { base, record, durations, groups, rules, checks } = readConfiguration({
		...LEAST,
		groups: { quick: {} },
		checks: [
			{ id: 'a', run: RUN },
			{
				id: 'b',
				run: ['npm', 'run', 'b'],
				name: 'B',
				group: 'quick',
				seconds: 9,
				always: true,
				alone: true
			}
		]
	});
	assert.deepEqual(
		[base, record, durations, groups, rules],
		['origin/main', 'record.json', null, { quick: {} }, []]
	);
	assert.deepEqual(checks, [
		{
			...{
				id: 'a',
				ordinal: 1,
				name: 'a',
				group: null,
				seconds: null,
				always: false,
				exclusive: false
			},
			...{ cmd: '$NODE_EXECUTABLE', args: ['a.cjs'], repro: 'node a.cjs' }
		},
		{
			...{
				id: 'b',
				ordinal: 2,
				name: 'B',
				group: 'quick',
				seconds: 9,
				always: true,
				exclusive: true
			},
			...{ cmd: 'npm', args: ['run', 'b'], repro: 'npm run b' }
		}
	]);
});

test('the configuration, a list of packages and what it names itself concern every check', () => {
	const { isEverywhere } = readConfiguration({ ...LEAST, everything: /^lib\// });
	const lists = ['package-lock.json', 'web/package-lock.json', 'pnpm-lock.yaml', 'yarn.lock'];
	for (const file of [FILE, ...lists, '.node-version', '.nvmrc', 'lib/a.js'])
		assert.equal(isEverywhere(file), true, file);
	for (const file of ['a.js', `web/${FILE}`, 'web/lib/a.js', 'package-lock.jsonc'])
		assert.equal(isEverywhere(file), false, file);
	assert.equal(readConfiguration(LEAST).isEverywhere('lib/a.js'), false);
});

test('an unknown word, a missing one or a wrong value is a fault, all said at once', () => {
	assert.deepEqual(faults({ base: undefined, chekcs: [] }), [
		'the configuration has an unknown "chekcs"; it may hold base, record, checks, durations, groups, rules, everything',
		'the configuration: "base" must be a branch of the remote, such as "origin/main"'
	]);
	assert.deepEqual(faults({ checks: [] }), ['the configuration has no check']);
	assert.deepEqual(faults({ everything: /a/g }), [
		'the configuration: "everything" must be a regular expression without the g and y flags'
	]);
	const checks = [
		{ id: 'a b', run: [] },
		{ id: 'c', run: RUN, alwais: true },
		null,
		{ id: 'd', run: RUN, seconds: 0, always: 1 }
	];
	assert.deepEqual(
		faults({ checks, groups: { quick: { frist: true } }, rules: [{ files: 'a' }] }),
		[
			'check a b: "id" must be letters, digits, ".", "_", "-"',
			'check a b: "run" must be a list: a program, then its arguments',
			'check c has an unknown "alwais"; it may hold id, run, name, group, seconds, always, alone',
			'check 3 must be an object',
			'check d: "seconds" must be a number above zero',
			'check d: "always" must be true or false',
			'group quick has an unknown "frist"; it may hold first',
			'rule 1: "files" must be a regular expression without the g and y flags',
			'rule 1: "run" must be a list of checks or groups',
			'rule 1: "why" must be a text'
		]
	);
	assert.throws(() => readConfiguration(undefined), ConfigurationError);
});

test('each value is judged, and what is missing is said when it is needed', () => {
	const is = 'the configuration:';
	const least = { base: undefined, record: undefined, checks: undefined };
	assert.deepEqual(faults(least), [
		`${is} "base" must be a branch of the remote, such as "origin/main"`,
		`${is} "record" must be the path of a JSON file`,
		`${is} "checks" must be a list`
	]);
	assert.deepEqual(faults({ base: '', record: 1, durations: '', groups: [], rules: {} }), [
		`${is} "base" must be a branch of the remote, such as "origin/main"`,
		`${is} "record" must be the path of a JSON file`,
		`${is} "durations" must be the path of a JSON file`,
		`${is} "groups" must be an object`,
		`${is} "rules" must be a list`
	]);
	const checks = [{}, { id: 'b', run: RUN, name: '', group: '', seconds: 0.5, alone: 'no' }];
	const groups = { quick: { first: 1 } };
	assert.deepEqual(faults({ checks, groups, rules: [{}] }), [
		'check 1: "id" must be letters, digits, ".", "_", "-"',
		'check 1: "run" must be a list: a program, then its arguments',
		'check b: "name" must be a text',
		'check b: "group" must be the name of a group',
		'check b: "alone" must be true or false',
		'group quick: "first" must be true or false',
		'rule 1: "files" must be a regular expression without the g and y flags',
		'rule 1: "run" must be a list of checks or groups',
		'rule 1: "why" must be a text'
	]);
});

test('a name that leads nowhere, or to two things, is a fault', () => {
	assert.deepEqual(
		faults({
			groups: { quick: {} },
			checks: [
				{ id: 'a', run: RUN },
				{ id: 'a', run: RUN, group: 'slow' },
				{ id: 'quick', run: RUN }
			],
			rules: [{ files: /a/, run: ['a', 'quick', 'lost'], why: 'x' }]
		}),
		[
			'two checks are named "a"',
			'"quick" names a check and a group',
			'check "a" is in "slow", which is no group',
			'rule 1 runs "lost", which is no check and no group'
		]
	);
});
