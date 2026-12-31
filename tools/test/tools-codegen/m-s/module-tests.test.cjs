// tools/test/tools-codegen/m-s/module-tests.test.cjs

/**
 * ==============================================================================
 * MODULE: Module Tests Codegen (Windows)
 * DESCRIPTION:
 * The four AutoHotkey files of codegen-module-tests.cjs are the committed ones,
 * and what it takes from Git: new files too, only AutoHotkey tests of the modules,
 * the shared files first.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { load } = require('../helpers/memory-sandbox.cjs');

const SCRIPT = 'codegen-module-tests.cjs';
const PACKAGE = `${repoPaths.rel('packages')}/group/one`;

/** Runs the generator over a listing of Git, and keeps what it would write or check. */
function run({ listed, ...options } = {}) {
	const calls = [];
	const asked = [];
	const modules = {
		'../lib/host/generated-file.cjs': { writeOrCheck: (call) => calls.push(call) }
	};
	if (listed)
		modules['../lib/host/git-paths.cjs'] = {
			gitPaths: (root, args) => (asked.push([root, args]), listed)
		};
	const result = load(SCRIPT, { modules, ...options });
	return { ...result, calls, asked };
}

test('the four files are the committed ones', () => {
	const { calls } = run({ main: true });
	assert.equal(calls.length, 4);
	assert.equal(new Set(calls.map(({ output }) => output)).size, 4);
	for (const { output, script, render } of calls) {
		assert.equal(script, repoPaths.rel('tools', `codegen/${SCRIPT}`));
		const file = `${repoPaths.REPO_ROOT}/${output}`;
		assert.equal(render(), fs.readFileSync(file, 'utf8'), output);
	}
	assert.equal(run().calls.length, 0, 'a module that loads it writes nothing');
});

test('Git is asked for the files of the modules, the ones not added yet included', () => {
	const { asked, exports: generator } = run({ listed: [] });
	generator.render();
	const wanted = ['ls-files', '-z', '--cached', '--others', '--exclude-standard', '--'];
	assert.deepEqual(asked, [[repoPaths.REPO_ROOT, [...wanted, repoPaths.rel('packages')]]]);
});

test('the shared files come first, then the tests, each by its name', () => {
	const unit = (name) => `${PACKAGE}/tests/windows/unit/${name}`;
	const { exports: generator } = run({
		listed: [
			unit('test_b.ahk'),
			unit('z_shared.ahk'),
			unit('test_a.ahk'),
			unit('a_shared.ahk'),
			unit('test_a.lua'),
			`${PACKAGE}/src/windows/engine.ahk`
		]
	});
	const text = generator.render();
	const names = [...text.matchAll(/^\t\tNames\["(.*)"\] := true$/gm)].map(([, name]) => name);
	assert.deepEqual(
		names.map((name) => name.split('/').at(-1)),
		['a_shared.ahk', 'z_shared.ahk', 'test_a.ahk', 'test_b.ahk']
	);
	const included = [...text.matchAll(/^#Include (.*)$/gm)].map(([, file]) => file);
	assert.deepEqual(
		included.map((file) => file.split('/').at(-1)),
		['a_shared.ahk', 'z_shared.ahk', 'test_a.ahk', 'test_b.ahk']
	);
});

test('two tests of one name keep the order Git gives', () => {
	const twice = ['a', 'b'].map((group) =>
		PACKAGE.replace('/group/', `/${group}/`).concat('/tests/windows/unit/test_a.ahk')
	);
	const text = run({ listed: twice }).exports.render();
	const included = [...text.matchAll(/^#Include (.*)$/gm)].map(([, file]) => file);
	assert.deepEqual(
		included.map((file) => file.split('/').at(-6)),
		['a', 'b']
	);
});
