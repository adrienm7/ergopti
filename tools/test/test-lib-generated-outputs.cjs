// tools/test/test-lib-generated-outputs.cjs

/**
 * ==============================================================================
 * MODULE: Generated Outputs Command Test
 * DESCRIPTION:
 * Publishes several planted outputs: the command writes them all, accepts them
 * when current, and names exactly the stale ones in a check.
 *
 * ROOT CAUSE ENCODED:
 * The generators of several files end here and no check covered it: a check that
 * looked at one output only would let the others drift.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { publish } = require('../lib/host/generated-outputs.cjs');

const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-outputs-'));
const rel = (name) => path.relative(REPO_ROOT, path.join(folder, name));
const real = { argv: process.argv, exit: process.exit, error: console.error, log: console.log };

/** Runs the command, returning its exit status and what it said on each stream. */
function run(outputs, ...args) {
	const result = { status: 0, out: [], error: [] };
	process.argv = ['node', 'generate.cjs', ...args];
	console.log = (line) => result.out.push(line);
	console.error = (line) => result.error.push(line);
	process.exit = (code) => {
		result.status = code;
		throw new Error('exit');
	};
	try {
		publish('planted tables', outputs);
	} catch (error) {
		if (error.message !== 'exit') throw error;
	} finally {
		Object.assign(process, { argv: real.argv, exit: real.exit });
		Object.assign(console, { log: real.log, error: real.error });
	}
	return result;
}

try {
	const outputs = {
		[rel('a/one.txt')]: 'é1',
		[rel('b/c/two.txt')]: 'two',
		[rel('three.txt')]: '3'
	};
	const names = Object.keys(outputs);
	const refused = run(outputs, '--check');
	assert.equal(refused.status, 1);
	assert.deepEqual(refused.out, [], 'a refusal is not followed by a success');
	assert.deepEqual(refused.error, [`Stale planted tables: ${names.join(', ')}.`]);
	assert.deepEqual(fs.readdirSync(folder), [], 'a check writes nothing');

	const written = run(outputs);
	assert.equal(written.status, 0);
	assert.equal(written.out.length, 1);
	assert.match(written.out[0], /Generated.*planted tables/);
	for (const [file, text] of Object.entries(outputs))
		assert.equal(fs.readFileSync(path.join(REPO_ROOT, file), 'utf8'), text, file);

	const current = run(outputs, '--check');
	assert.equal(current.status, 0);
	assert.deepEqual(current.error, []);
	assert.match(current.out.join(), /planted tables.*current/);

	fs.writeFileSync(path.join(folder, 'three.txt'), 'edited');
	fs.rmSync(path.join(folder, 'a/one.txt'));
	assert.deepEqual(run(outputs, '--check').error, [
		`Stale planted tables: ${rel('a/one.txt')}, ${rel('three.txt')}.`
	]);
	run(outputs);
	fs.writeFileSync(path.join(folder, 'three.txt'), 'edited');
	assert.equal(run(outputs, '--check').status, 1, 'one stale output is enough');
	run(outputs);
	assert.equal(run(outputs, '--check').status, 0, 'writing repairs every stale output');
} finally {
	fs.rmSync(folder, { recursive: true, force: true });
}
console.log('[OK] generated outputs command: every output is written, or each stale one named.');
