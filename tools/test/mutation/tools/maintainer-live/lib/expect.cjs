// tools/test/mutation/tools/maintainer-live/lib/expect.cjs

/**
 * ==============================================================================
 * MODULE: Live Check Expectations
 * DESCRIPTION:
 * Runs one scripted check and states its verdict and, on the passing run, the
 * whole conversation with the driver kept beside the tests in journals/.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { expandJournal, keptJournal } = require('./journal-text.cjs');
const { makeWorld } = require('./world.cjs');

const JOURNALS = path.join(__dirname, 'journals');

/**
 * A verdict with the one word whose spelling differs between the check's text and
 * this repository's American English written neutrally, as « dimmed ».
 */
const neutral = ({ state, detail }) => ({
	state,
	detail: detail.replace(/\bgr[ae]yed\b/g, 'dimmed')
});

/**
 * Runs a check in a world of its own.
 * @param {string} id Check identifier.
 * @param {object} options World options.
 * @returns {Promise<{verdict: object, lines: string[], world: object}>}
 */
async function runCheck(id, options) {
	const world = makeWorld(options);
	try {
		const verdict = await world.run(id);
		return { verdict, lines: world.lines(), world };
	} finally {
		world.dispose();
	}
}

/**
 * Asserts a verdict.
 * @param {string} id Check identifier.
 * @param {object} options World options.
 * @param {string} state PASS, FAIL or NOT EXECUTED.
 * @param {string} detail Exact detail.
 */
async function assertVerdict(id, options, state, detail) {
	const { verdict } = await runCheck(id, options);
	assert.deepEqual(neutral(verdict), { state, detail });
}

/**
 * Asserts the passing verdict and what was sent to the driver to reach it.
 * WRITE_JOURNALS=1 rewrites the journal after a deliberate change of a check.
 * @param {string} id Check identifier.
 * @param {object} options World options.
 * @param {string} detail Exact detail.
 */
async function assertPass(id, options, detail) {
	const { verdict, lines } = await runCheck(id, options);
	assert.deepEqual(neutral(verdict), { state: 'PASS', detail });
	const file = path.join(JOURNALS, `${id}.txt`);
	const journal = [`# The conversation of ${id} with its driver`, ...lines];
	if (process.env.WRITE_JOURNALS) fs.writeFileSync(file, keptJournal(`${journal.join('\n')}\n`));
	assert.deepEqual(journal, expandJournal(fs.readFileSync(file, 'utf8')).split('\n').slice(0, -1));
}

module.exports = { assertPass, assertVerdict, neutral, runCheck };
