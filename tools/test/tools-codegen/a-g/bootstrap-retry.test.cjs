// tools/test/tools-codegen/a-g/bootstrap-retry.test.cjs

/**
 * ==============================================================================
 * MODULE: Bootstrap Retry Generator Behaviour
 * DESCRIPTION:
 * The network retry budgets reach the shell script and the Lua table from one
 * canonical file: a malformed budget or an unbound shell variable is refused,
 * and --check writes nothing.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const generator = require('../../../codegen/network/codegen-bootstrap-retry.cjs');
const proxy = require('../../../codegen/network/codegen-proxy-precedence.cjs');
const { makeTree, loadLua } = require('../helpers/script-tree-theme.cjs');

// =================================
// =================================
// ======= 1/ Fixtures =============
// =================================
// =================================

const DATA = { schema_version: 1, admission_seconds: 11, idle_seconds: 22, retirement_seconds: 33 };
const raw = (data = DATA) => `${JSON.stringify(data, null, '\t')}\n`;
const SHELL = `#!/bin/sh
CURL_CONNECT_TIMEOUT_SEC=1
CURL_STALL_SEC=2
CURL_MAX_TIME_SEC=3
echo "\${https_proxy:-\${HTTPS_PROXY:-\${all_proxy:-}}}"
`;
const POLICY = {
	environment_precedence: { https: ['HTTPS_PROXY', 'https_proxy', 'all_proxy'] },
	system_lookup_environment_exclusions: ['HTTPS_PROXY', 'https_proxy']
};
const PATCHED = SHELL.replace('SEC=1', 'SEC=11')
	.replace('SEC=2', 'SEC=22')
	.replace('SEC=3', 'SEC=33');

// =================================
// =================================
// ======= 2/ Rendering ============
// =================================
// =================================

test('the budgets replace only the three shell bindings and fill the Lua table', () => {
	const out = generator.render(raw(), SHELL);
	assert.equal(out[generator.SHELL], PATCHED);
	assert.deepEqual(loadLua(out[generator.LUA]), {
		admission_seconds: 11,
		idle_seconds: 22,
		retirement_seconds: 33,
		source_sha256: crypto.createHash('sha256').update(raw()).digest('hex')
	});
	const projected = generator.render(raw(), SHELL, POLICY)[generator.SHELL];
	assert.equal(projected, proxy.project(PATCHED, POLICY));
	assert.ok(projected.includes('${HTTPS_PROXY:-${https_proxy:-${all_proxy:-}}}'), projected);
});

// =================================
// =================================
// ======= 3/ Refusals =============
// =================================
// =================================

test('budgets outside the closed schema are refused', () => {
	const bad = [null, 5, [], { ...DATA, extra: 1 }, { ...DATA, schema_version: 2 }];
	const missing = { ...DATA, extra: 1 };
	delete missing.idle_seconds;
	bad.push(missing);
	for (const key of ['admission_seconds', 'idle_seconds', 'retirement_seconds'])
		for (const value of [0, -1, 1.5, '30', 2 ** 53, null]) bad.push({ ...DATA, [key]: value });
	for (const data of bad)
		assert.throws(() => generator.validate(data), /retry data refused/, JSON.stringify(data));
	assert.equal(generator.validate(DATA), DATA);
});

test('non-canonical bytes are refused', () => {
	for (const text of [JSON.stringify(DATA), raw().slice(0, -1), `${raw()}\n`])
		assert.throws(() => generator.render(text, SHELL), /canonical bytes refused/);
});

test('each shell variable must be bound exactly once to a positive integer', () => {
	for (const name of ['CURL_CONNECT_TIMEOUT_SEC', 'CURL_STALL_SEC', 'CURL_MAX_TIME_SEC']) {
		const line = new RegExp(`${name}=\\d`);
		for (const shell of [
			SHELL.replace(line, `OTHER=1`),
			`${SHELL}${name}=9\n`,
			SHELL.replace(line, `${name}=0`),
			SHELL.replace(line, `${name}=$X`),
			SHELL.replace(line, `${name}=`)
		])
			assert.throws(() => generator.render(raw(), shell), /shell binding refused/, shell);
	}
});

// =================================
// =================================
// ======= 4/ Files ================
// =================================
// =================================

const project = (t) =>
	makeTree(t, {
		files: {
			[generator.SOURCE]: raw(),
			[generator.SHELL]: SHELL,
			[proxy.SOURCE]: POLICY
		}
	});

test('--check refuses a missing or stale projection and writes nothing', (t) => {
	const tree = project(t);
	assert.throws(() => generator.generate(tree.root, { check: true }), /projection drifted/);
	assert.equal(tree.read(generator.SHELL), SHELL);
	assert.equal(tree.exists(generator.LUA), false);

	const outputs = generator.generate(tree.root);
	for (const [file, text] of Object.entries(outputs)) assert.equal(tree.read(file), text);
	assert.equal(tree.read(generator.SHELL), proxy.project(PATCHED, POLICY));
	assert.doesNotThrow(() => generator.generate(tree.root, { check: true }));

	tree.write(generator.LUA, `${tree.read(generator.LUA)}-- edited\n`);
	assert.throws(() => generator.generate(tree.root, { check: true }), /projection drifted/);
});
