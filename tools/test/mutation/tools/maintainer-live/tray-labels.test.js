// tools/test/mutation/tools/maintainer-live/tray-labels.test.js

/**
 * ==============================================================================
 * MODULE: Live Checks, The Switch That Restarted The Driver
 * DESCRIPTION:
 * A row that restarts the driver is named, whichever it is; one error is enough,
 * and only the log line of a switched-off Metrics proves it went off.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { runCheck } from './lib/expect.cjs';

/** A driver restarting at every click, typing `typed` in turn. */
function restarting(typed, run = {}) {
	let pid = 0;
	let settles = 0;
	const values = typed.map((value) => `value=${value}`);
	return {
		script: {
			// The first settle is the wait for the boot, not a click.
			quiesce: () => ({ pid: ++pid, reloaded: (settles += 1) > 1 }),
			run: { rows: 'Enable [checked]', edit_value: values, ...run }
		}
	};
}
const restarted = (...labels) => labels.map((label) => `${label} restarted the driver`).join('; ');
const detailOf = async (id, options) => (await runCheck(id, options)).verdict.detail;

test('every hotstring switch that restarts the driver is named', async () => {
	const typed = ['ASA ', 'asa ', 'ASA ', 'asa ', 'ASA ', 'asa ', 'ASA,', 'asa,', 'ASA '];
	assert.equal(
		await detailOf('hotstring-switches-live', restarting(typed)),
		restarted(
			'the master off',
			'the master on',
			'the section off',
			'the section on',
			'the Space off',
			'Clear all',
			'Restore'
		)
	);
});

test('every layout switch that restarts the driver is named', async () => {
	assert.equal(
		await detailOf('emulation-live', restarting(['ctri', 'qwer', 'ctri', 'qwer', 'ctri'])),
		restarted('the base layers off', 'the base layers on', 'the category off', 'the category on')
	);
});

test('every Metrics switch that restarts the driver is named by its round', async () => {
	const run = {
		click_confirming: (args, session) =>
			session.logs.push(`Metrics switched off live ${Math.random()}`)
	};
	assert.equal(
		await detailOf('metrics-live', restarting(['abc', 'abc'], run)),
		restarted(
			'Metrics on (first)',
			'Metrics off (first)',
			'Metrics on (second)',
			'Metrics off (second)'
		)
	);
});

test('another new log line does not say that Metrics went off', async () => {
	let clicks = 0;
	const detail = await detailOf('metrics-live', {
		script: {
			run: {
				edit_value: ['value=abc', 'value=abc'],
				click_confirming: (args, session) => session.logs.push(`something ${(clicks += 1)}`)
			}
		}
	});
	assert.equal(
		detail,
		'first: the log does not say Metrics went off; second: the log does not say Metrics went off'
	);
});

test('a single logged error fails a check typed by hand', async () => {
	const detail = await detailOf('shortcuts-live', {
		script: {
			errors: ['[ERROR] one'],
			run: { edit_value: ['WORD', 'word', 'WORD', 'word'].map((value) => `value=${value}`) }
		}
	});
	assert.equal(detail, 'the log holds an error: [ERROR] one');
});
