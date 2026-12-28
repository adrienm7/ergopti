// tools/test/mutation/tools/maintainer-live/checks-ai.test.js

/**
 * ==============================================================================
 * MODULE: Live Checks, The AI Switched Off
 * DESCRIPTION:
 * With the AI off the driver must start nothing, bind nothing and dim what it
 * cannot do; each of these has its own message when it does not.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import configKeys from '../../../../lib/_generated/config_keys.cjs';
import { assertPass, assertVerdict, runCheck } from './lib/expect.cjs';

const state = (o = {}) =>
	Object.entries({ enabled: 0, await: 1, navslot: 0, scans: 0, graph: 'full', ...o })
		.map(([key, value]) => `${key}=${value}`)
		.join(' ');

/**
 * The AI-off driver. `o` bends one answer.
 * @param {object} [o] before, after (ai_state), profiles, ollama, refused,
 *     info, drivers, logs, errors, skip.
 */
function inertWorld(o = {}) {
	const states = [o.before ?? state(), o.after ?? state()];
	const profiles = [...(o.profiles ?? ['p1', 'p1'])];
	const ollama = [...(o.ollama ?? [[], []])];
	return {
		skip: o.skip,
		processes: () => ollama.shift(),
		script: {
			drivers: o.drivers,
			logs: o.logs ?? ['hotkeys: the system refused them (x)'],
			errors: o.errors,
			run: {
				ai_state: () => states.shift(),
				rows: () => profiles.shift(),
				ai_hotkey_refused: o.refused ?? 'settled=1 await=1 notified=1',
				info: o.info ?? 'pid=100'
			}
		}
	};
}
const OFF = 'ai-off-inert';
const running = [{ pid: 9, name: 'ollama.exe' }];

test('ai-off-inert passes when nothing of the AI starts', async () => {
	await assertPass(
		OFF,
		inertWorld(),
		'no sweep, no navigation plan, Ctrl+2/3 inert, no Ollama; a refused hotkey settles, notifies, logs and the driver serves'
	);
});

test('ai-off-inert ignores processes that only mention Ollama', async () => {
	const shell = [{ pid: 5, name: 'powershell.exe' }];
	const { verdict } = await runCheck(OFF, inertWorld({ ollama: [[], shell] }));
	assert.equal(verdict.state, 'PASS', verdict.detail);
	const kept = [
		[running[0], { pid: 3, name: 'Ollama app.exe' }],
		[{ pid: 3, name: 'Ollama app.exe' }, running[0]]
	];
	const same = await runCheck(OFF, inertWorld({ ollama: kept }));
	assert.equal(same.verdict.state, 'PASS', same.verdict.detail);
});

for (const [name, o, detail] of [
	[
		'the switch-on not awaited',
		{ before: state({ await: 0 }) },
		'the AI hotkeys do not wait for the switch-on'
	],
	['a navigation plan', { before: state({ navslot: 2 }) }, 'a navigation plan is active (slot 2)'],
	['a sweep at start', { before: state({ scans: 3 }) }, 'a server sweep reported 3 servers'],
	['a profile moved', { profiles: ['p1', 'p2'] }, 'Ctrl+2/3 changed the AI profile'],
	['a late sweep', { after: state({ scans: 1 }) }, 'a sweep started after the hotkeys'],
	['an Ollama started', { ollama: [[], running] }, 'an Ollama process started'],
	['an error', { errors: ['[ERROR] a', 'b'] }, 'the log holds an error: [ERROR] a'],
	[
		'a hotkey not settled',
		{ refused: 'settled=0 await=1 notified=1' },
		'a refused hotkey: {"settled":"0","await":"1","notified":"1"}'
	],
	[
		'a hotkey no longer awaited',
		{ refused: 'settled=1 await=0 notified=1' },
		'a refused hotkey: {"settled":"1","await":"0","notified":"1"}'
	],
	[
		'a refusal not notified',
		{ refused: 'settled=1 await=1 notified=0' },
		'a refused hotkey: {"settled":"1","await":"1","notified":"0"}'
	],
	['a silent driver', { info: 'none' }, 'the driver stopped answering'],
	['a dead driver', { drivers: 0 }, 'the driver did not survive the refusal'],
	['no log of the cause', { logs: [] }, 'the refusal was not logged with its cause']
])
	test(`ai-off-inert fails on ${name}`, async () => {
		await assertVerdict(OFF, inertWorld(o), 'FAIL', detail);
	});

test('ai-off-inert is not judged with the AI on, nor beside another driver', async () => {
	await assertVerdict(
		OFF,
		inertWorld({ before: state({ enabled: 1 }) }),
		'NOT EXECUTED',
		'the AI is on in a default configuration'
	);
	await assertVerdict(OFF, inertWorld({ skip: 'busy' }), 'NOT EXECUTED', 'busy');
});

const AGENT = 'ai-agent-unavailable-row';
function agentWorld(o = {}) {
	const tree = o.tree ?? ['Script', 'AI agent (soon)', 'x'];
	return {
		script: {
			errors: o.errors,
			run: {
				translate: 'text=soon',
				tree: (args, session) =>
					fs.writeFileSync(path.join(session.live, 'tree.txt'), tree.join('\n')),
				rows: (args) =>
					args[0] === '.'
						? (o.submenu ?? 'AI > a [disabled] | AI > b | ')
						: (o.shown ?? 'AI agent (soon)  [disabled]')
			}
		}
	};
}

test('the unavailable agent is one dimmed root row that says why', async () => {
	await assertPass(AGENT, agentWorld(), 'disabled root row "soon", 1 AI rows usable');
});

for (const [name, o, detail] of [
	['no agent row', { tree: ['x'] }, 'the tree holds 0 AI agent rows'],
	[
		'two agent rows',
		{ tree: ['AI agent soon', 'AI agent soon'] },
		'the tree holds 2 AI agent rows'
	],
	['an indented row', { tree: [' AI agent soon'] }, 'the row is not a root leaf:  AI agent soon'],
	['a submenu', { tree: ['AI agent soon [+]'] }, 'the row is not a root leaf: AI agent soon [+]'],
	['no reason', { tree: ['AI agent'] }, 'the row does not say "soon": AI agent'],
	['an enabled row', { shown: 'AI agent' }, 'the row is enabled: AI agent'],
	['an unusable submenu', { submenu: 'AI > a [disabled]' }, 'the AI submenu has no enabled row'],
	['an error', { errors: ['[ERROR] g'] }, 'the log holds an error: [ERROR] g']
])
	test(`the agent row check fails on ${name}`, async () => {
		await assertVerdict(AGENT, agentWorld(o), 'FAIL', detail);
	});

const PREDICT = 'test-prediction-ai-off';
function predictWorld(o = {}) {
	const logs = o.logs ?? [];
	return {
		script: {
			logs: ['Test prediction #1'],
			errors: o.errors,
			run: {
				ai_state: o.before ?? state(),
				translate: 'text=Category off: enable it',
				rows: (args, session) => {
					session.logs.push(...logs);
					return o.row ?? 'AI > Test a prediction — Category off  [disabled]';
				},
				dialogs: o.dialogs ?? 'dialogs='
			}
		}
	};
}

test('Test a prediction is dimmed, says why and sends nothing', async () => {
	await assertPass(PREDICT, predictWorld(), 'dimmed with "Category off", nothing sent, no dialog');
});

for (const [name, o, detail] of [
	['two rows', { row: 'a | b' }, 'the AI submenu holds 2 Test a prediction rows'],
	['an enabled row', { row: 'x Category off' }, 'the row is enabled: x Category off'],
	['no reason', { row: 'x [disabled]' }, 'the row does not say "Category off": x [disabled]'],
	['a sent test', { logs: ['Test prediction #2'] }, 'a test prediction was sent'],
	['a dialog', { dialogs: 'dialogs=D' }, 'a dialog opened'],
	['an error', { errors: ['[ERROR] t'] }, 'the log holds an error: [ERROR] t']
])
	test(`the Test a prediction check fails on ${name}`, async () => {
		await assertVerdict(PREDICT, predictWorld(o), 'FAIL', detail);
	});

test('the Test a prediction check is not judged with the AI on', async () => {
	await assertVerdict(
		PREDICT,
		predictWorld({ before: state({ enabled: 1 }) }),
		'NOT EXECUTED',
		'the AI is on in a default configuration'
	);
});

const VARIANT = 'ai-off-variant-switch-on';
const ON_KEY = `"llm"."enabled" = true\n`;
const SAVED = 'llm.enabled saved; reloading';

/**
 * The full driver selects the variant, the variant switches the AI on.
 * @param {object} [o] states, pumps before the variant is selected, select
 *     (false: never), rows, config, saved, reloaded, keep, drivers, errors.
 */
function variantWorld(o = {}) {
	const states = [...(o.states ?? [state(), state({ graph: 'off' }), state({ enabled: 1 })])];
	let pumps = o.pumps ?? 1;
	const forwarder = (session) =>
		path.join(session.code.windows, '_generated', 'ai_off', 'ai', 'graph.ahk');
	const select = (session) => {
		if (o.select === false) return;
		fs.mkdirSync(path.dirname(forwarder(session)), { recursive: true });
		fs.writeFileSync(forwarder(session), '');
	};
	return {
		skip: o.skip,
		script: {
			drivers: o.drivers,
			errors: o.errors,
			logs: [SAVED],
			quiesce: () => ({ pid: 300, reloaded: o.reloaded ?? true }),
			run: {
				pump: (args, session) => {
					pumps -= 1;
					if (pumps === 0) select(session);
				},
				ai_state: () => states.shift(),
				translate: 'text=Enable (AI)',
				rows: o.rows ?? 'Artificial Intelligence > Enable (AI)  [checked]',
				click: (args, session) => {
					if (o.saved ?? true) session.logs.push(SAVED);
					session.write('autohotkey/config.toml', o.config ?? ON_KEY);
					if (!o.keep) fs.rmSync(forwarder(session), { force: true });
				}
			}
		}
	};
}
const VARIANT_PASS =
	'full boot selected the variant; the variant (pid 200) saved llm.enabled = true and reloaded into the full graph (pid 300) with the AI on';

test('the AI-off variant switches the AI on and reloads into the full graph', async () => {
	assert.equal(configKeys.KEY.LLM_ENABLED, 'llm.enabled');
	await assertPass(VARIANT, variantWorld({ pumps: 3 }), VARIANT_PASS);
});

test('the variant check waits at most 20 s for the selection', async () => {
	const { verdict, world } = await runCheck(VARIANT, variantWorld({ select: false }));
	assert.equal(
		verdict.detail,
		'the full boot did not select the AI-off variant for the next start'
	);
	assert.ok(world.journal.length < 60);
});

for (const [name, o, detail] of [
	[
		'another graph at start',
		{ states: [state({ graph: 'off' })] },
		'the first boot parsed the off graph'
	],
	[
		'a second boot in full',
		{ states: [state(), state()] },
		'the second boot is not the AI-off variant: {"enabled":"0","await":"1","navslot":"0","scans":"0","graph":"full"}'
	],
	[
		'a second boot with the AI on',
		{ states: [state(), state({ graph: 'off', enabled: 1 })] },
		'the second boot is not the AI-off variant: {"enabled":"1","await":"1","navslot":"0","scans":"0","graph":"off"}'
	],
	['two switch rows', { rows: 'a | b' }, "the variant's IA submenu holds 2 switch rows"],
	['a dimmed switch', { rows: 'a [disabled]' }, "the variant's AI switch is dimmed: a [disabled]"],
	['no reload', { reloaded: false }, 'the switch did not reload the driver'],
	['no log of the save', { saved: false }, 'the switch did not log its save and reload'],
	[
		'a setting not saved',
		{ config: '"llm"."enabled" = false\n' },
		'config.toml holds llm.enabled = false'
	],
	[
		'a reload into the variant',
		{ states: [state(), state({ graph: 'off' }), state({ graph: 'off', enabled: 1 })] },
		'the reload parsed the off graph'
	],
	[
		'an AI read off',
		{ states: [state(), state({ graph: 'off' }), state()] },
		'the reloaded driver reads the AI switch off'
	],
	['a variant still selected', { keep: true }, 'the AI-off forwarder is still selected'],
	['two drivers', { drivers: 2 }, '2 drivers run after the reload'],
	['an error', { errors: ['[ERROR] v'] }, 'the log holds an error: [ERROR] v']
])
	test(`the variant check fails on ${name}`, async () => {
		await assertVerdict(VARIANT, variantWorld(o), 'FAIL', detail);
	});

test('the variant check is not judged with the AI on, nor beside another driver', async () => {
	await assertVerdict(
		VARIANT,
		variantWorld({ states: [state({ enabled: 1 })] }),
		'NOT EXECUTED',
		'the AI is on in a default configuration'
	);
	await assertVerdict(VARIANT, variantWorld({ skip: 'busy' }), 'NOT EXECUTED', 'busy');
});
