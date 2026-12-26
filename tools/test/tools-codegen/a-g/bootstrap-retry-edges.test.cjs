// tools/test/tools-codegen/a-g/bootstrap-retry-edges.test.cjs

/**
 * ==============================================================================
 * MODULE: Bootstrap Retry Budget Edges
 * DESCRIPTION:
 * The smallest budget is one second, only a plain object is a budget, and the
 * command line's --check writes nothing on a drifted projection.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT } = require('#paths');
const { load } = require('../helpers/memory-sandbox.cjs');

const SCRIPT = 'network/codegen-bootstrap-retry.cjs';
const { exports: generator } = load(SCRIPT);
const DATA = { schema_version: 1, admission_seconds: 1, idle_seconds: 1, retirement_seconds: 1 };

test('a budget of one second is accepted', () => {
	assert.equal(generator.validate(DATA), DATA);
});

test('an array or a function carrying the four fields is no budget', () => {
	for (const data of [Object.assign([], DATA), Object.assign(() => 0, DATA)])
		assert.throws(() => generator.validate(data), /retry data refused/);
});

test('--check on the command line refuses a drifted table and writes nothing', () => {
	const table = path.join(REPO_ROOT, generator.LUA);
	const edited = `${fs.readFileSync(table, 'utf8')}-- edited\n`;
	let run;
	assert.throws(
		() => {
			run = load(SCRIPT, { main: true, argv: ['--check'], files: { [table]: edited } });
		},
		{ message: 'Bootstrap retry projection drifted.' }
	);
	assert.equal(run, undefined);
});
