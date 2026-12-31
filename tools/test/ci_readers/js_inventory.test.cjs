// tools/test/ci_readers/js_inventory.test.cjs

/**
 * ==============================================================================
 * MODULE: JS Feature Inventory Refusals Tests
 * DESCRIPTION:
 * lib/js-feature-inventory.cjs reads the suite.json files that say which checks exist. Every
 * inventory it cannot trust is refused, with the reason, and what it answers is the caller's own.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');
const { rel } = require('../../lib/repo-paths.cjs');
const Inventory = require('../lib/js-feature-inventory.cjs');

const check = (id, ordinal, more = {}) => ({
	id,
	ordinal,
	name: `check ${id}`,
	cmd: 'node',
	args: [`${id}.cjs`],
	repro: `node ${id}.cjs`,
	...more
});
const manifest = (feature, checks, more = {}) => ({ schema_version: 1, feature, checks, ...more });
const ALPHA = manifest('alpha', [
	check('one', 1, { platforms: ['linux', 'darwin'], requires: ['lua', 'cc'], always: true }),
	check('three', 3, { exclusive: true })
]);
const BETA = manifest('beta-2', [check('two', 2, { cmd: 'npm' })]);
const refusal = (message) => ({ message: `Invalid JS feature inventory: ${message}` });

/** Writes a root of features; `also` changes the folder before it is read. */
function load(t, features = { alpha: ALPHA, 'beta-2': BETA }, also = () => {}) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-inventory-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const folder = path.join(root, rel('tools.test'), 'features');
	fs.mkdirSync(folder, { recursive: true });
	for (const [name, value] of Object.entries(features)) {
		fs.mkdirSync(path.join(folder, name));
		fs.writeFileSync(path.join(folder, name, 'suite.json'), JSON.stringify(value));
	}
	also(folder);
	return Inventory.loadInventory(root);
}

test('the checks are listed in their global order, each with its feature', (t) => {
	const { features, checks } = load(t);
	assert.deepEqual(features, ['alpha', 'beta-2']);
	assert.deepEqual(checks, [
		{ ...ALPHA.checks[0], feature: 'alpha' },
		{ ...BETA.checks[0], feature: 'beta-2' },
		{ ...ALPHA.checks[1], feature: 'alpha' }
	]);
});

test('the digest is of the sorted content, whatever the order of the keys', (t) => {
	const sorted = (value) =>
		Array.isArray(value)
			? value.map(sorted)
			: value && typeof value === 'object'
				? Object.fromEntries(
						Object.entries(value)
							.sort(([a], [b]) => (a < b ? -1 : 1))
							.map(([key, each]) => [key, sorted(each)])
					)
				: value;
	const expected = createHash('sha256')
		.update(JSON.stringify(sorted([ALPHA, BETA])))
		.digest('hex');
	assert.equal(load(t).digest, expected);
	const turned = Object.fromEntries(Object.entries(ALPHA).reverse());
	assert.equal(load(t, { alpha: turned, 'beta-2': BETA }).digest, expected);
	const renamed = { ...BETA, checks: [{ ...BETA.checks[0], name: 'other' }] };
	assert.notEqual(load(t, { alpha: ALPHA, 'beta-2': renamed }).digest, expected);
});

const one = (more) => ({ alpha: manifest('alpha', [check('one', 1, more)]) });
const without = (key) => {
	const { [key]: _, ...rest } = check('one', 1);
	return { alpha: manifest('alpha', [rest]) };
};

for (const [message, ...cases] of [
	[
		'object required',
		{ alpha: null },
		{ alpha: [] },
		{ alpha: 7 },
		{ alpha: manifest('alpha', [null]) }
	],
	[
		'missing field',
		{ alpha: { schema_version: 1, feature: 'alpha' } },
		...['id', 'ordinal', 'name', 'cmd', 'args', 'repro'].map(without)
	],
	['unknown field', { alpha: manifest('alpha', [check('one', 1)], { note: 1 }) }, one({ note: 1 })],
	[
		'invalid feature identity',
		...['Alpha', '2a', 'a_b', 'a--b', 'a-', '-a'].map((name) => ({
			[name]: manifest(name, [check('one', 1)])
		}))
	],
	[
		'wrong feature schema or identity',
		{ alpha: manifest('beta', [check('one', 1)]) },
		{ alpha: { ...ALPHA, schema_version: 2 } }
	],
	['empty feature checks', { alpha: manifest('alpha', []) }, { alpha: manifest('alpha', {}) }],
	[
		'invalid host prerequisite',
		...[[], 'lua', ['lua', 'lua'], ['lua', 'nothing']].map((requires) => one({ requires }))
	],
	['always must be true when present', one({ always: false }), one({ always: 1 })],
	['exclusive must be true when present', one({ exclusive: false }), one({ exclusive: 'yes' })],
	[
		'duplicate or invalid check identity',
		...['', 'One', '1one', 'o_e', 'one\n', 7].map((id) => one({ id })),
		{ alpha: manifest('alpha', [check('one', 1), check('one', 2, { name: 'b' })]) }
	],
	[
		'duplicate or unordered global ordinal',
		...[0, -1, 1.5, '1', null].map((ordinal) => one({ ordinal })),
		{ alpha: manifest('alpha', [check('one', 2), check('two', 1)]) },
		{ alpha: manifest('alpha', [check('one', 1), check('two', 1)]) },
		{ alpha: manifest('alpha', [check('one', 1)]), 'beta-2': manifest('beta-2', [check('two', 1)]) }
	],
	[
		'duplicate or invalid check name',
		...['', 'a\nb', 'a\rb', 'a\0b', 7].map((name) => one({ name })),
		{ alpha: manifest('alpha', [check('one', 1, { name: 'x' }), check('two', 2, { name: 'x' })]) }
	],
	['a check name cannot carry the NOT EXECUTED summary marker', one({ name: 'x NOT EXECUTED y' })],
	['unknown command owner', one({ cmd: 'bash' }), one({ cmd: 7 })],
	[
		'empty or invalid command arguments',
		...[[], 'x', [''], ['a', 7], ['a\nb']].map((args) => one({ args }))
	],
	['empty reproduction command', one({ repro: '' }), one({ repro: 7 })],
	[
		'duplicate command identity',
		{ alpha: manifest('alpha', [check('one', 1), check('two', 2, { args: ['one.cjs'] })]) },
		{
			alpha: manifest('alpha', [
				check('one', 1),
				check('two', 2, { args: ['one.cjs'], cmd: '$NODE_EXECUTABLE' })
			])
		}
	],
	[
		'invalid platform projection',
		...[[], 'linux', ['linux', 'linux'], ['linux', 'freebsd']].map((platforms) =>
			one({ platforms })
		)
	],
	[
		'missing global ordinal',
		{ alpha: manifest('alpha', [check('one', 1), check('three', 3)]) },
		{ alpha: manifest('alpha', [check('one', 2)]) }
	]
])
	test(`refused: ${message}`, (t) => {
		assert.ok(cases.length > 0);
		for (const features of cases)
			assert.throws(() => load(t, features), refusal(message), JSON.stringify(features));
	});

test('the same words run by npm are another command', (t) => {
	const checks = [check('one', 1), check('two', 2, { args: ['one.cjs'], cmd: 'npm' })];
	assert.equal(load(t, { alpha: manifest('alpha', checks) }).checks.length, 2);
});

test('refused: a folder that holds anything but its one manifest', (t) => {
	const broken = (also, message) =>
		assert.throws(
			() => load(t, { alpha: manifest('alpha', [check('one', 1)]) }, also),
			refusal(message)
		);
	assert.throws(() => load(t, {}), refusal('empty feature directory'));
	broken(
		(folder) => fs.writeFileSync(path.join(folder, 'notes.md'), ''),
		'orphan file or linked feature'
	);
	broken(
		(folder) => fs.symlinkSync(path.join(folder, 'alpha'), path.join(folder, 'linked')),
		'orphan file or linked feature'
	);
	const orphan = 'missing or orphan feature manifest';
	broken((folder) => fs.writeFileSync(path.join(folder, 'alpha', 'zzz.json'), '{}'), orphan);
	broken((folder) => fs.mkdirSync(path.join(folder, 'empty')), orphan);
	const manifestOf = (folder) => path.join(folder, 'alpha', 'suite.json');
	broken(
		(folder) => fs.renameSync(manifestOf(folder), path.join(folder, 'alpha', 'other.json')),
		orphan
	);
	broken((folder) => {
		fs.rmSync(manifestOf(folder));
		fs.mkdirSync(manifestOf(folder));
	}, orphan);
	broken((folder) => {
		fs.renameSync(manifestOf(folder), path.join(folder, '..', 'moved.json'));
		fs.symlinkSync(path.join(folder, '..', 'moved.json'), manifestOf(folder));
	}, orphan);
});

const ids = (checks) => checks.map(({ id }) => id);

test('a feature is selected for one system, in the global order', (t) => {
	const inventory = load(t);
	assert.deepEqual(ids(Inventory.selectFeature(inventory, null, 'linux')), ['one', 'two', 'three']);
	assert.deepEqual(ids(Inventory.selectFeature(inventory, null, 'win32')), ['two', 'three']);
	assert.deepEqual(ids(Inventory.selectFeature(inventory, 'alpha', 'darwin')), ['one', 'three']);
	assert.deepEqual(
		ids(Inventory.selectFeature(inventory, null)),
		ids(Inventory.selectFeature(inventory, null, process.platform))
	);
	for (const feature of ['', 'gamma', undefined, 7])
		assert.throws(
			() => Inventory.selectFeature(inventory, feature, 'linux'),
			refusal('unknown or empty feature selector')
		);
	assert.throws(
		() => Inventory.selectFeature(inventory, null, 'freebsd'),
		refusal('unknown execution platform')
	);
	const only = load(t, { alpha: manifest('alpha', [check('one', 1, { platforms: ['win32'] })]) });
	assert.throws(
		() => Inventory.selectFeature(only, 'alpha', 'linux'),
		refusal('empty selected feature')
	);
});

test('checks are selected by name, an unknown one refused', (t) => {
	const inventory = load(t);
	const select = (names, platform = 'linux') =>
		ids(Inventory.selectChecks(inventory, names, platform));
	assert.deepEqual(select(['three', 'one', 'three']), ['one', 'three']);
	assert.deepEqual(select(['three', 'one'], 'win32'), ['three']);
	assert.deepEqual(ids(Inventory.selectChecks(inventory, ['two'])), ['two']);
	for (const names of [[], 'one', [''], ['one', 7]])
		assert.throws(() => select(names), refusal('empty check selector'));
	assert.throws(
		() => select(['one', 'four', 'five', 'four']),
		refusal('unknown check identity four, five')
	);
	assert.throws(() => select(['one'], 'freebsd'), refusal('unknown execution platform'));
});

test('what a selection answers is a copy, and a check without systems gains none', (t) => {
	const inventory = load(t);
	for (const select of [
		() => Inventory.selectFeature(inventory, null, 'linux'),
		() => Inventory.selectChecks(inventory, ['one', 'two'], 'linux')
	]) {
		const [first, second] = select();
		assert.deepEqual(first, inventory.checks[0]);
		assert.deepEqual(second, inventory.checks[1]);
		first.args.push('x');
		first.platforms.push('win32');
		first.id = 'changed';
		assert.deepEqual(select()[0], { ...ALPHA.checks[0], feature: 'alpha' });
	}
});
