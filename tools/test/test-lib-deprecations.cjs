// tools/test/test-lib-deprecations.cjs

/**
 * ==============================================================================
 * MODULE: Deprecation Rules Boundary Test
 * DESCRIPTION:
 * Replays the exact bounds of the deprecation policy on planted entries: the
 * version order, the first version that may remove a surface, the fields of an
 * entry and what each refusal names.
 *
 * ROOT CAUSE ENCODED:
 * The policy test planted one version per rule, away from its bound, so a rule
 * off by one, or one that ignored a part of a version, passed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { SCRIPT_WARNING, check, compare } = require('../lib/product/deprecations.cjs');

const entry = {
	id: 'old-name',
	module: 'studio',
	kind: 'export',
	name: 'oldName',
	since: '1.10.2',
	removal: '2.0.0',
	replacement: 'newName'
};

/** Checks one entry, changed by `changes`, against a module at `version`. */
function problems(changes = {}, version = '1.10.2', state = 'warns') {
	const tree = { versionOf: () => version, exportWarns: () => state, scriptWarns: () => state };
	return check({ schema: 1, deprecations: [{ ...entry, ...changes }] }, tree);
}

/** Requires exactly one problem, holding every given text. */
function refused(actual, ...texts) {
	assert.equal(actual.length, 1, JSON.stringify(actual));
	for (const text of ['« old-name »', ...texts])
		assert.ok(actual[0].includes(text), `${actual[0]} names ${text}`);
}

for (const [low, high] of [
	['1.2.3', '1.2.4'],
	['1.2.9', '1.3.0'],
	['1.9.9', '2.0.0'],
	['1.9.0', '1.10.0'],
	['1.0.9', '1.0.10'],
	['9.0.0', '10.0.0']
]) {
	assert.ok(compare(low, high) < 0, `${low} is below ${high}`);
	assert.ok(compare(high, low) > 0, `${high} is above ${low}`);
	assert.equal(compare(high, high), 0);
}

for (const register of [
	{ schema: 2, deprecations: [] },
	{ schema: 1, deprecations: {} },
	{ schema: 1 }
])
	assert.match(
		check(register, {}).join(' and '),
		/^schema 1 with a [^&]*$/,
		JSON.stringify(register)
	);
assert.deepEqual(check({ schema: 1, deprecations: [] }, {}), []);

// The version that starts the deprecation is not ahead of itself.
assert.deepEqual(problems(), []);
refused(problems({}, '1.10.1'), 'since 1.10.2', 'studio 1.10.1');

// Fields: every one a non-empty text, and no other.
refused(problems({ module: 5 }), 'missing module, unknown none');
refused(problems({ module: '', name: undefined }), 'missing module, name, unknown none');
refused(problems({ extra: 1, more: 2 }), 'missing none, unknown extra, more');
refused(problems({ module: '' }), 'id, module, kind, name, since, removal, replacement');

for (const id of ['x', 'a1', 'one-two', 'one-two-three'])
	assert.deepEqual(problems({ id }), [], `${id} is an id`);
for (const id of ['Old', 'Old-name', 'old-', '-old', 'old--name', 'old_name', 'old name'])
	assert.equal(problems({ id }).length, 1, `${id} is no id`);
const twice = check(
	{ schema: 1, deprecations: [entry, entry] },
	{ versionOf: () => '1.10.2', exportWarns: () => 'warns' }
);
refused(twice, 'unique');

refused(problems({ kind: 'file' }), 'export, npm-script');

for (const bad of ['v1.0.0', '1.0.0-beta', '1.0', '1.0.0.0', '1.x.0']) {
	refused(problems({ since: bad }), 'MAJOR.MINOR.PATCH');
	refused(problems({ removal: bad }), 'MAJOR.MINOR.PATCH');
	refused(problems({}, bad), 'studio', 'version');
}
refused(problems({}, null), 'studio', 'version');

// A removal is the start of a later major version.
for (const removal of ['1.0.0', '2.1.0', '2.0.1']) {
	const [first] = problems({ removal }, '1.10.2');
	assert.ok(first.includes('later major version'), `${removal} is refused: ${first}`);
}
assert.deepEqual(problems({ removal: '3.0.0' }), []);

// Below the removal the surface exists and warns; from it on, it is gone.
refused(problems({}, '1.99.99', 'absent'), 'oldName', 'before 2.0.0', 'studio');
refused(problems({}, '1.99.99', 'silent'), 'oldName', 'JSDoc @deprecated naming old-name');
for (const state of ['warns', 'silent'])
	refused(problems({}, '2.0.0', state), 'studio 2.0.0', 'removal 2.0.0', 'remove oldName');
assert.deepEqual(problems({}, '2.0.0', 'absent'), []);

const [script] = problems({ kind: 'npm-script' }, '1.99.99', 'silent');
assert.ok(script.includes(`${SCRIPT_WARNING} old-name first`), script);
assert.ok(!script.includes('JSDoc'), 'a script is not told to write a JSDoc tag');
assert.match(SCRIPT_WARNING, /^node \.\/tools\/dev\/deprecated-script\.cjs$/);
assert.ok(require('node:fs').existsSync(require.resolve('../dev/deprecated-script.cjs')));

// Each kind is looked up where it lives, by its own id.
const calls = [];
const spy = {
	versionOf: (...args) => calls.push(['version', ...args]) && '1.10.2',
	exportWarns: (...args) => calls.push(['export', ...args]) && 'warns',
	scriptWarns: (...args) => calls.push(['script', ...args]) && 'warns'
};
check(
	{ schema: 1, deprecations: [entry, { ...entry, id: 'old-script', kind: 'npm-script' }] },
	spy
);
assert.deepEqual(calls, [
	['version', 'studio'],
	['export', 'studio', 'oldName', 'old-name'],
	['version', 'studio'],
	['script', 'oldName', 'old-script']
]);
console.log('[OK] deprecation rules: every bound of the policy holds on planted entries.');
