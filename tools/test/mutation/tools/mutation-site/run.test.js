// tools/test/mutation/tools/mutation-site/run.test.js

/**
 * ==============================================================================
 * MODULE: The End Of A Test File Of The Site
 * DESCRIPTION:
 * The exit code is what the runner reads: zero for a test that reached its end, one
 * for any that did not, and a code of its own for one the machine did not let run.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import test from 'node:test';

import {
	InfrastructureError,
	timeLimit
} from '../../../../mutation/modules/svelte-site/infrastructure.mjs';
import { skip } from './lib/browser-here.js';

const INDEX = new URL('../../../../mutation/modules/svelte-site/index.mjs', import.meta.url).href;

/** How a process ends that runs these bodies one after the other. */
function ended(...bodies) {
	const script = bodies.map((body, at) => `await run('test ${at}', async () => {${body}});`);
	const { status, stdout, stderr } = spawnSync(
		process.execPath,
		[
			'--input-type=module',
			'-e',
			`import { run, openSite, InfrastructureError } from ${JSON.stringify(INDEX)};\n${script.join('\n')}`
		],
		{ encoding: 'utf8' }
	);
	return { status, stdout, stderr };
}

test('a test that reaches its end passes, and says so', () => {
	assert.deepEqual(ended('', ''), { status: 0, stdout: 'PASS test 0\nPASS test 1\n', stderr: '' });
});

test('a test that fails says why, and no later one hides it', () => {
	const { status, stdout, stderr } = ended('', 'throw new Error("why");', '');
	assert.deepEqual([status, stdout], [1, 'PASS test 0\nPASS test 2\n']);
	assert.match(stderr, /^FAIL test 1\nError: why\n/);
});

test('one that never settles, or ends the process itself, is no pass', () => {
	const stuck = ended('await new Promise(() => {});');
	assert.notEqual(stuck.status, 0);
	assert.equal(stuck.stdout, '');
	assert.equal(ended('process.exit();').status, 1);
});

test('one the machine did not let run ends by a code of its own', () => {
	assert.equal(InfrastructureError.EXIT_CODE, 86);
	const { status, stderr } = ended('throw new InfrastructureError("no browser");');
	assert.equal(status, 86);
	assert.match(stderr, /^FAIL test 0\n.*no browser/);
	assert.equal(ended('throw new InfrastructureError("a");', '').status, 86);
});

test('the pages left open are closed, and their errors fail the test', { skip }, () => {
	const late = `const view = await openSite().open();
	const thrown = view.page.waitForEvent('pageerror');
	await view.page.evaluate(() => { setTimeout(() => { throw new Error('late'); }); });
	await thrown;`;
	const { status, stderr } = ended(late);
	assert.equal(status, 1);
	assert.match(stderr, /The page threw 1 uncaught error\(s\)/);
	assert.equal(ended('await openSite().open(); await openSite().open();').status, 0);
});

test('a machine without a browser is told apart from a failing page', () => {
	const none = `process.env.CHROMIUM_EXECUTABLE = '/none/chromium'; await openSite().open();`;
	const { status, stderr } = ended(none);
	assert.equal(status, 86);
	assert.match(stderr, /Chromium did not start/);
});

test('a test has fifteen seconds and five times its own time, in whole milliseconds', () => {
	assert.deepEqual([0, 100, 0.1].map(timeLimit), [15000, 15500, 15001]);
});
