// tools/test/tools-codegen/m-s/platform-stages-command.test.cjs

/**
 * ==============================================================================
 * MODULE: Platform Stage Marks, The Command
 * DESCRIPTION:
 * Runs the generator of the release stages on README files that still say the old
 * stage of a system: it writes those files and no other one, and with --check it
 * names them and writes nothing.
 *
 * ROOT CAUSE ENCODED:
 * The files are kept by hand between the marks. A run that wrote a file already
 * right, or a check that wrote at all, would mix its change with somebody's text.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');

const repoPaths = require('#paths');
const { ROOT, load, until } = require('../helpers/memory-sandbox.cjs');

const SCRIPT = 'codegen-platform-stages.cjs';
const { FILES } = require(repoPaths.abs('tools.codegen', SCRIPT));
const kept = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');

/** These files with a stage no system has, in the place of the real one. */
const outdated = (...files) =>
	Object.fromEntries(
		files.map((rel) => {
			const text = kept(rel).replace(/(<!-- stage:[a-z]+ -->).*?(<!-- \/stage -->)/, '$1 (old)$2');
			assert.notEqual(text, kept(rel), `${rel} holds no mark`);
			return [path.join(ROOT, rel), text];
		})
	);

test('only the files that say an old stage are written', async () => {
	const [first, second] = FILES;
	const run = load(SCRIPT, { files: outdated(second), expose: ['main'] });
	await run.internals.main(false);
	assert.deepEqual([...run.writes], [[path.join(ROOT, second), kept(second)]]);
	assert.ok(!run.writes.has(path.join(ROOT, first)));
	assert.equal(run.process.exitCode, undefined);
});

test('the check passes on the files of the repository', async () => {
	const run = load(SCRIPT, { expose: ['main'] });
	await run.internals.main(true);
	assert.deepEqual([run.errors, run.process.exitCode, run.writes.size], [[], undefined, 0]);
});

test('the check names every old file, writes none and fails', async () => {
	const run = load(SCRIPT, { files: outdated(...FILES), main: true, argv: ['--check'] });
	await until(() => run.process.exitCode !== undefined);
	assert.equal(run.process.exitCode, 1);
	assert.deepEqual(run.errors, [`${FILES.join(', ')}: stale; run npm run gen:platform-stages`]);
	assert.equal(run.writes.size, 0);
});
