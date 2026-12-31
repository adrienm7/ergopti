// tools/test/tools-codegen/m-s/platform-stages.test.cjs

/**
 * ==============================================================================
 * MODULE: Platform Stage Marks Command
 * DESCRIPTION:
 * The command writes the files whose marks are out of date, and only those; with
 * --check it names them and writes nothing; loaded by a module it does neither.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { setTimeout: pause } = require('node:timers/promises');
const { ROOT, load } = require('../helpers/memory-sandbox.cjs');
const { FILES } = require('../../../codegen/codegen-platform-stages.cjs');

const SCRIPT = 'codegen-platform-stages.cjs';
const at = (file) => path.join(ROOT, file);
const current = (file) => fs.readFileSync(at(file), 'utf8');
/** The text of a file with the mark of one system emptied. */
const stale = (file) =>
	current(file).replace(
		/<!-- stage:linux -->.*?<!-- \/stage -->/g,
		'<!-- stage:linux --><!-- /stage -->'
	);

/** Runs the command and waits for what it writes or says, a while when nothing is due. */
async function run(options, isDone = () => false) {
	const result = load(SCRIPT, options);
	for (let turn = 0; turn < 60 && !isDone(result); turn++) await pause(50);
	return result;
}

const planted = (...files) => Object.fromEntries(files.map((file) => [at(file), stale(file)]));

test('the files with a stale mark are written, and only those', async () => {
	assert.equal(FILES.length, 2);
	for (const file of FILES) assert.notEqual(stale(file), current(file), file);
	const both = await run(
		{ main: true, files: planted(...FILES) },
		({ writes }) => writes.size === 2
	);
	assert.deepEqual(Object.fromEntries(both.writes), {
		[at(FILES[0])]: current(FILES[0]),
		[at(FILES[1])]: current(FILES[1])
	});
	assert.deepEqual(both.errors, []);
	const last = await run({ main: true, files: planted(FILES[1]) }, ({ writes }) => writes.size > 0);
	assert.deepEqual([...last.writes.keys()], [at(FILES[1])]);
});

test('--check names the stale files, fails and writes nothing', async () => {
	const options = { main: true, argv: ['--check'], files: planted(...FILES) };
	const { errors, writes, process } = await run(options, (one) => one.errors.length > 0);
	assert.deepEqual(errors, [`${FILES.join(', ')}: stale; run npm run gen:platform-stages`]);
	assert.equal(process.exitCode, 1);
	assert.equal(writes.size, 0);
	const one = { ...options, files: planted(FILES[1]) };
	const alone = await run(one, (result) => result.errors.length > 0);
	assert.deepEqual(alone.errors, [`${FILES[1]}: stale; run npm run gen:platform-stages`]);
});

test('a module that loads it changes nothing, and current files are left alone', async () => {
	const loaded = await run({ files: planted(...FILES) });
	const checked = await run({ main: true, argv: ['--check'] });
	const written = await run({ main: true });
	for (const { errors, writes, process } of [loaded, checked, written])
		assert.deepEqual([errors, writes.size, process.exitCode], [[], 0, undefined]);
});
