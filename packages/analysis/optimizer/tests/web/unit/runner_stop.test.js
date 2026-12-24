// packages/analysis/optimizer/tests/web/unit/runner_stop.test.js

/**
 * ==============================================================================
 * MODULE: Optimizer Runner Stop Tests
 * DESCRIPTION:
 * A share of a run posts its result once, whenever it is stopped. « Stop »
 * reaches every worker of a run, those that have finished included: such a one
 * used to post its result again, the page counted it as another share's, and
 * the run failed without its layout.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { TEXT, openPage } = require('../support/optimizer_page.js');

const page = openPage({ mount: false });
const RUNNER = page.window.LAYOUT_OPTIMIZER_RUNNER;

/** Starts a small run; `onMessage` hears each message after it is noted. */
function start(onMessage = () => {}) {
	const types = [];
	const runner = RUNNER.start(
		{
			start: page.E.libraryLayouts()[0],
			options: {},
			tables: page.E.ngramsFromText(TEXT),
			analysis: { keyboard: 'iso' },
			share: 1,
			seed: 3,
			restarts: 1,
			firstRestart: 0,
			iterations: 12,
			startMode: 'layout',
			identity: { id: 'found', name: 'Found' }
		},
		(message) => {
			types.push(message.type);
			onMessage(message, runner);
		}
	);
	return { runner, types };
}

const results = (types) => types.filter((type) => type === 'done').length;

test('a run that has finished says nothing more when it is stopped', async () => {
	const { runner, types } = start();
	await page.clock.advance(1000);
	const said = types.slice();
	assert.equal(said.at(-1), 'done');
	runner.stop();
	await page.clock.advance(1000);
	assert.deepEqual(types, said);
});

test('a run stopped while it reports posts its result once', async () => {
	const { types } = start((message, runner) => {
		if (message.type === 'progress') runner.stop();
	});
	await page.clock.advance(1000);
	assert.equal(types.at(-1), 'done');
	assert.equal(results(types), 1);
});

test('a run stopped before its first slice still posts its result, once', async () => {
	const { runner, types } = start();
	runner.stop();
	await page.clock.advance(1000);
	assert.equal(results(types), 1);
});
