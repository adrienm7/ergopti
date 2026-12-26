// tools/test/mutation/tools/maintainer-live/checks-reload.test.js

/**
 * ==============================================================================
 * MODULE: Live Checks, Boot And Reload
 * DESCRIPTION:
 * The boot and reload checks against a scripted driver: what they send, what
 * they pass with, and the message each broken behavior gets.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

import { parse } from 'smol-toml';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { assertPass, assertVerdict } from './lib/expect.cjs';

const timings = parse(
	fs.readFileSync(
		repoPaths.abs('ergoptia.shared', 'core', 'timing', 'data', 'constants.toml'),
		'utf8'
	)
);
const findKey = (table, name) => {
	for (const [key, value] of Object.entries(table)) {
		if (key === name) return value;
		if (value && typeof value === 'object') {
			const inner = findKey(value, name);
			if (inner !== undefined) return inner;
		}
	}
	return undefined;
};
const BUDGET = findKey(timings, 'driver_reload_ms');

test('harness-boot passes with what the driver answered', async () => {
	await assertPass(
		'harness-boot',
		{ script: { run: { info: 'pid=100 x', tree: 'tree=12' } } },
		'pid 100; pid=100 x; tree=12'
	);
});

const reloaded = (pid = 200) => ({ pid, reloaded: true });
const joinScript = (change = {}) => ({
	script: {
		quiesce: () => reloaded(),
		logs: ['Reload requested by menu', 'click joined the reload in flight'],
		...change
	}
});

test('reload-click-joins passes on one reload, one join and one driver', async () => {
	await assertPass(
		'reload-click-joins',
		joinScript(),
		'two clicks, one reload (pid 100 -> 200), the second logged as joined, one driver'
	);
});

for (const [name, change, detail] of [
	[
		'no reload',
		{ quiesce: () => ({ pid: 100, reloaded: false }) },
		'the Reload click did not reload the driver'
	],
	[
		'two requests',
		{ logs: ['Reload requested by a', 'Reload requested by b', 'joined the reload in flight'] },
		'2 reloads were requested, one expected'
	],
	[
		'no join',
		{ logs: ['Reload requested by a'] },
		'the second click was not logged as joined (0 lines)'
	],
	['two drivers', { drivers: 2 }, '2 drivers run after the reload'],
	['an error', { errors: ['[ERROR] boom', 'other'] }, 'the log holds an error: [ERROR] boom']
])
	test(`reload-click-joins fails on ${name}`, async () => {
		await assertVerdict('reload-click-joins', joinScript(change), 'FAIL', detail);
	});

/**
 * The reload command check's world: each stage can be broken on its own.
 * @param {object} [o] Broken answers.
 */
function commandWorld(o = {}) {
	const outcomes = [...(o.outcomes || [done(), done()])];
	const infos = [...(o.infos || ['suspended=1', 'suspended=1'])];
	const settles = [...(o.settles || [reloaded(101), reloaded(102), reloaded(103)])];
	const drivers = [...(o.drivers || [1, 1, 1])];
	const measured = o.measured || [100, 100, 100];
	let stage = 0;
	return {
		spawn: (file) => (file === 'powershell.exe' ? outcomes.shift() : undefined),
		script: {
			run: {
				info: () => infos.shift(),
				reload_request_during_reload: o.during ?? 'result=joined'
			},
			quiesce: () => settles[stage++],
			drivers: () => drivers[stage - 1],
			errors: o.errors,
			logs: [
				...measured.map((ms, i) => `${i} Reload completed in ${ms} ms`),
				...(o.full ? ['reloading into the full graph'] : []),
				...(o.warnings || []),
				...(o.joined ?? ['joined the reload in flight'])
			]
		}
	};
}
const done = (state = 'completed', status = 0, text) => ({
	status,
	stdout: text ?? `noise\n{"state":"${state}"}\n`
});
const summary = (during, ms, warnings, first = '100 -> 101') =>
	`idle completed (pid ${first}); paused completed and stayed paused; a request during a reload joined it (${during}); one driver each time; reloads measured ${ms} ms (budget ${BUDGET} ms, ${warnings} warning(s))`;

test('reload-command passes through idle, paused and joined reloads', async () => {
	await assertPass('reload-command', commandWorld(), summary('joined', '100, 100, 100', 0));
});

test('reload-command counts the extra restart into the full graph', async () => {
	await assertVerdict(
		'reload-command',
		commandWorld({ full: true, measured: [100, 100, 100, 100], during: '' }),
		'PASS',
		summary('result not read', '100, 100, 100, 100', 0)
	);
});

test('reload-command accepts one warning per reload over budget, none at the budget', async () => {
	const measured = [BUDGET, BUDGET + 1, 5];
	await assertVerdict(
		'reload-command',
		commandWorld({ measured, warnings: ['Over budget: reload x'] }),
		'PASS',
		summary('joined', measured.join(', '), 1)
	);
});

const stay = { pid: 101, reloaded: false };
for (const [name, broken, detail] of [
	[
		'idle exit code',
		{ outcomes: [done('completed', 3)] },
		'idle: exit 3, noise\n{"state":"completed"}'
	],
	['idle state', { outcomes: [done('refused')] }, 'idle: exit 0, noise\n{"state":"refused"}'],
	['idle unreadable', { outcomes: [done('', 0, 'garbage')] }, 'idle: exit 0, garbage'],
	[
		'idle stderr only',
		{ outcomes: [{ status: 1, stdout: '', stderr: ' why ' }] },
		'idle: exit 1, why'
	],
	[
		'idle no restart',
		{ settles: [{ pid: 100, reloaded: false }] },
		'idle: the request completed but the driver did not change'
	],
	['idle two drivers', { drivers: [2] }, 'idle: 2 drivers run afterwards'],
	['no pause', { infos: ['suspended=0'] }, 'paused: the Suspend row did not pause the driver'],
	['paused exit', { outcomes: [done(), done('completed', 1, 'x')] }, 'paused: exit 1, x'],
	[
		'paused state',
		{ outcomes: [done(), done('failed', 0, '{"state":"failed"}')] },
		'paused: exit 0, {"state":"failed"}'
	],
	['paused unreadable', { outcomes: [done(), done('', 0, 'zzz')] }, 'paused: exit 0, zzz'],
	['paused no reload', { settles: [reloaded(101), stay] }, 'paused: the driver did not reload'],
	[
		'pause dropped',
		{ infos: ['suspended=1', 'suspended=0'] },
		'paused: the reload dropped the pause'
	],
	['paused two drivers', { drivers: [1, 3] }, 'paused: 3 drivers run afterwards'],
	[
		'during no reload',
		{ settles: [reloaded(101), reloaded(102), stay] },
		'during a reload: the driver did not reload'
	],
	['during two drivers', { drivers: [1, 1, 2] }, 'during a reload: 2 drivers run afterwards'],
	['not joined', { joined: [] }, 'during a reload: the request was not logged as joined'],
	['missing measure', { measured: [1, 2] }, 'TIM-01: 2 reload measures for 3 reloads'],
	['unreadable measure', { measured: [1, 'x', 3] }, 'TIM-01: 3 reload measures for 3 reloads'],
	[
		'missing warning',
		{ measured: [BUDGET + 1, 1, 2] },
		`TIM-01: 0 over-budget warnings for 1 reloads over ${BUDGET} ms (${BUDGET + 1}, 1, 2 ms)`
	],
	[
		'spurious warning',
		{ warnings: ['Over budget: reload'] },
		`TIM-01: 1 over-budget warnings for 0 reloads over ${BUDGET} ms (100, 100, 100 ms)`
	],
	['a logged error', { errors: ['[FATAL] x'] }, 'the log holds an error: [FATAL] x']
])
	test(`reload-command fails on ${name}`, async () => {
		await assertVerdict('reload-command', commandWorld(broken), 'FAIL', detail);
	});

test('reload-command asks PowerShell for the control script of the session', async () => {
	const { runCheck } = await import('./lib/expect.cjs').then((m) => m.default);
	const { world } = await runCheck('reload-command', commandWorld());
	const [call] = world.spawned;
	assert.equal(call.file, 'powershell.exe');
	assert.deepEqual(call.args.slice(0, 4), ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File']);
	assert.equal(call.args[4], repoPaths.abs('tools', 'control', 'request_driver_reload.ps1'));
	assert.deepEqual(call.args.slice(5), ['-TimeoutMs', '90000']);
	assert.equal(call.options.env.LOCALAPPDATA, world.sessions[0].root);
	assert.equal(call.options.encoding, 'utf8');
	assert.equal(call.options.timeout, 150000);
	assert.equal(call.options.windowsHide, true);
});

const flushScript = (change = {}) => ({
	script: {
		quiesce: () => reloaded(),
		logs: ['Reload deferred while the log flush'],
		run: { dialogs: 'dialogs=' },
		...change
	}
});

test('reload-over-a-log-flush passes when the reload is deferred once', async () => {
	await assertPass(
		'reload-over-a-log-flush',
		flushScript(),
		'the reload was deferred once and completed; one driver: true'
	);
	await assertVerdict(
		'reload-over-a-log-flush',
		flushScript({ drivers: 2 }),
		'PASS',
		'the reload was deferred once and completed; one driver: false'
	);
});

for (const [name, change, detail] of [
	['a refusal', { logs: ['Reload refused after launch now'] }, 'Reload refused after launch now'],
	['an error', { errors: ['[ERROR] e'] }, 'the log holds an error: [ERROR] e'],
	['no reload', { quiesce: () => stay }, 'the driver did not reload'],
	['no deferral', { logs: [] }, 'the close request did not land on the held flush'],
	['a dialog', { run: { dialogs: 'dialogs=Error' } }, 'a dialog is on screen: dialogs=Error']
])
	test(`reload-over-a-log-flush fails on ${name}`, async () => {
		await assertVerdict('reload-over-a-log-flush', flushScript(change), 'FAIL', detail);
	});

const quitScript = (change = {}, code = 0) => ({
	script: {
		logs: ['Shutdown deferred while the log flush'],
		run: {
			click: (args, session) => {
				session.child.exitCode = code;
			}
		},
		...change
	}
});

test('quit-over-a-log-flush passes when one Quit exits cleanly', async () => {
	await assertPass(
		'quit-over-a-log-flush',
		quitScript(),
		'the Quit was deferred once and exited with no error'
	);
});

test('quit-over-a-log-flush waits for the exit, at most 30 s', async () => {
	const { runCheck } = await import('./lib/expect.cjs').then((m) => m.default);
	const { verdict, lines } = await runCheck('quit-over-a-log-flush', quitScript({ run: {} }));
	assert.equal(verdict.detail, 'the Quit ended with null, 0 expected');
	assert.equal(lines.at(-1), 'sleep 100 x300');
});

for (const [name, change, code, detail] of [
	['another code', {}, 2, 'the Quit ended with 2, 0 expected'],
	['an error', { errors: ['[ERROR] q'] }, 0, 'the log holds an error: [ERROR] q'],
	['no deferral', { logs: [] }, 0, 'the Quit did not land on the held flush'],
	[
		'a refusal shown',
		{ logs: ['Shutdown deferred while the log flush', 'Quit was refused'] },
		0,
		'the user was told of a refusal'
	]
])
	test(`quit-over-a-log-flush fails on ${name}`, async () => {
		await assertVerdict('quit-over-a-log-flush', quitScript(change, code), 'FAIL', detail);
	});
