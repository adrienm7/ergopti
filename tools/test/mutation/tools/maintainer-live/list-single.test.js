// tools/test/mutation/tools/maintainer-live/list-single.test.js

/**
 * ==============================================================================
 * MODULE: Live Checks, One Problem Alone
 * DESCRIPTION:
 * A single difference must fail its check, and the details of a row nobody else
 * reads: the folder opened for Win+S, the wait for its log, the global Restore.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { assertVerdict, runCheck } from './lib/expect.cjs';
import scopes from './lib/scope-driver.cjs';
import worldModule from './lib/world.cjs';
import layoutIds from './lib/layout-ids.cjs';

const { makeWorld } = worldModule;
const { scopeWorld } = scopes;

test('one key off the recommended values fails the Win group check', async () => {
	const keys = { a: 1, b: 1, c: 1 };
	const written = [keys, { b: 1, c: 1 }, { a: 2, b: 1, c: 1 }];
	const toml = (entries) =>
		Object.entries(entries)
			.map(([key, value]) => `"shortcuts"."keyboard"."meta_${key}" = ${value}\n`)
			.join('');
	await assertVerdict(
		'keyboard-group-scope',
		{
			script: {
				run: {
					rows: 'Enable shortcuts [checked]',
					click: (args, session) => session.write('autohotkey/config.toml', toml(written.shift()))
				}
			}
		},
		'FAIL',
		'Restore did not return to the recommended values: shortcuts.keyboard.meta_a'
	);
});

test('Win+S selects a folder that really exists and waits 12 s for each log', async () => {
	let existed = null;
	const world = makeWorld({
		script: {
			run: {
				edit_select: (args) => {
					if (args[0].endsWith('win s folder')) existed = fs.statSync(args[0]).isDirectory();
				}
			}
		}
	});
	try {
		await world.run('win-s-open-target');
		assert.equal(existed, true);
		assert.deepEqual(
			world.lines().filter((line) => line.startsWith('sleep')),
			['sleep 250 x48', 'sleep 250 x48', 'sleep 250 x48']
		);
	} finally {
		world.dispose();
	}
});

test('two saved pair keys are both named', async () => {
	const rows = ['Escape + Tab', 'caps', 'caps hold'];
	const { verdict } = await runCheck('keycombo-pair-saved', {
		script: {
			run: {
				rows: () => rows.shift(),
				pair_assign: (args, session) =>
					session.write(
						'autohotkey/config.toml',
						'key_combinations_a = "caps_word"\nkey_combinations_b = "caps_word"\n'
					)
			}
		}
	});
	assert.match(verdict.detail, /^tap saved \(key_combinations_a, key_combinations_b\) and shown/);
});

test('the two retired orders are both named', async () => {
	const { verdict } = await runCheck('old-config-migration', {
		script: {
			start: (session) =>
				session.write('autohotkey/config.toml', '[hotstrings.order_overrides]\na = [1]\nb = [2]\n')
		}
	});
	assert.ok(
		verdict.detail.includes(
			'the retired section orders stay: hotstrings.order_overrides.a, hotstrings.order_overrides.b'
		),
		verdict.detail
	);
});

test('a global Restore row is named when it goes wrong', async () => {
	const { verdict } = await runCheck(
		'clear-restore-categories',
		scopeWorld({ dialog: (label) => (label === 'Global Restore' ? 'dialogs=W' : undefined) })
	);
	assert.equal(verdict.detail, 'Global Restore: a dialog stays open: dialogs=W');
});

test('one registry layout missing from the picker is named', async () => {
	const index = JSON.parse(
		fs.readFileSync(repoPaths.abs('layouts.registry', 'index.json'), 'utf8')
	);
	const offered = index.layouts
		.filter((layout) => ![layoutIds.ERGOPTI_ID, layoutIds.PLUS_ID].includes(layout.id))
		.map((layout) => ({ id: layout.id, label: layout.name || layout.id }));
	const last = offered.pop();
	const world = makeWorld({
		windows: repoPaths.abs('ergoptia.windows'),
		script: {
			quiesce: () => ({ pid: 1, reloaded: true }),
			run: {
				rows: 'a > b > c',
				emulation_choices: JSON.stringify(offered),
				foreground_chars: 'chars=q hkl=1'
			}
		}
	});
	try {
		const verdict = await world.run('layout-emulation-row');
		assert.ok(
			verdict.detail.includes(`the picker does not list the registry layouts ${last.label}`),
			verdict.detail
		);
	} finally {
		world.dispose();
	}
});
