// tools/test/mutation/tools/maintainer-live/list-categories.test.js

/**
 * ==============================================================================
 * MODULE: Live Checks, Categories Switched On And Rows Missing
 * DESCRIPTION:
 * The menu each check opens to switch its category on, a row that is not there
 * at all, and the waits and differences of one that must still be caught.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { runCheck } from './lib/expect.cjs';
import scopes from './lib/scope-driver.cjs';

const { scopeWorld } = scopes;

/** The click that switched a category on, for a check whose enable rows are off. */
async function switches(id) {
	const { lines } = await runCheck(id, {
		script: { run: { rows: (args) => (args[0].startsWith('^Enable') ? 'M > Enable' : '') } }
	});
	return lines.filter(
		(line) => line.includes('run click_confirming ["."') && line.includes('^Enable')
	);
}

for (const [id, menu, enable] of [
	['keyboard-group-scope', 're:Shortcuts$', 'Enable shortcuts'],
	['hotstring-delays-recommended-cleared', 're:Hotstrings \\\\(', 'Enable hotstrings']
])
	test(`${id} switches its category on in its own menu`, async () => {
		const [first] = await switches(id);
		assert.ok(first.includes(`[".","${menu}","re:^${enable}"]`), first);
	});

test('the gestures are switched on in the Gestures menu', async () => {
	const { lines } = await runCheck('gestures-info-row', {
		script: {
			run: {
				rows: (args) =>
					args[0].startsWith('^Enable')
						? 'Gestures > Enable gestures'
						: 'Tray Gestures > Info…  [disabled]'
			}
		}
	});
	assert.ok(
		lines.some((line) => line.includes('[".","re:Gestures$","re:^Enable gestures"]')),
		lines.join('\n')
	);
});

test('a number-row choice the menu lacks reads as empty', async () => {
	const { verdict } = await runCheck('number-row-inert-choice', { script: { run: { rows: 'x' } } });
	assert.ok(
		verdict.detail.startsWith('digits: the chosen order reads "", expected '),
		verdict.detail
	);
});

test('one toggle lost by the successor is enough', async () => {
	const { verdict } = await runCheck('menu-click-replay', {
		script: {
			clickReport: ['clicked', 'clicked', 'clicked', 'clicked'],
			files: {
				'autohotkey/config.toml':
					'metrics.private_filter_enabled = false\nmetrics.secure_filter_enabled = false\n'
			},
			quiesce: () => ({ pid: 2, reloaded: true }),
			run: { dialogs: 'dialogs=' }
		}
	});
	assert.equal(
		verdict.detail,
		'metrics.system_auth_filter_enabled not applied by the successor (handed: 0, replayed: 0)'
	);
});

test('a global Clear that changes nothing is named even when Restore does', async () => {
	const { verdict } = await runCheck(
		'clear-restore-categories',
		scopeWorld({
			mutate: (label, next, state) => {
				if (label === 'Global Clear') {
					next.config = { ...state.config };
					next.tap = state.tap;
				}
				if (label === 'Global Restore') next.config['layout.more'] = '1';
			}
		})
	);
	assert.equal(verdict.detail, 'the global Clear or Restore changed nothing');
});

test('the refused hotkey needs its own log line', async () => {
	const { verdict } = await runCheck('ai-off-inert', {
		processes: () => [],
		script: {
			logs: ['another line'],
			run: {
				ai_state: 'enabled=0 await=1 navslot=0 scans=0',
				ai_hotkey_refused: 'settled=1 await=1 notified=1',
				info: 'pid=1'
			}
		}
	});
	assert.equal(verdict.detail, 'the refusal was not logged with its cause');
});

test('the refusal notice is awaited eight seconds', async () => {
	const { lines, verdict } = await runCheck('quit-refused-during-write', {
		script: { logs: ['Quit waits: a global configuration writer', 'Quit gave up waiting'] }
	});
	assert.equal(verdict.detail, 'the user was not told of the refusal');
	assert.equal(lines.at(-1), 'sleep 250 x32');
});
