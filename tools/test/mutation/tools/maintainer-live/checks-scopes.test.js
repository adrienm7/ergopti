// tools/test/mutation/tools/maintainer-live/checks-scopes.test.js

/**
 * ==============================================================================
 * MODULE: Live Checks, Clear All And Restore Of Every Category
 * DESCRIPTION:
 * A sound driver passes; each way of damaging the user's files, of leaving a
 * category's scope or of touching the machine's touchpad is named.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { assertPass, runCheck } from './lib/expect.cjs';
import { AI_PREVIEW, firstFactoryName, privateKey, scopeWorld } from './lib/scope-driver.cjs';

const ID = 'clear-restore-categories';
const PASS =
	'keys changed by Clear/Restore: Tap-Holds 2/2, Shortcuts 1/1, Gestures 1/1, Keyboard layout 1/1, Hotstrings 2/1, global 6/6';

test('clear-restore-categories passes on a sound driver', async () => {
	await assertPass(ID, scopeWorld(), PASS);
});

/**
 * Asserts a failing run.
 * @param {object} knobs scopeWorld knobs.
 * @param {string|RegExp} detail Expected detail.
 */
async function fails(knobs, detail) {
	const { verdict } = await runCheck(ID, scopeWorld(knobs));
	assert.equal(verdict.state, 'FAIL', verdict.detail);
	if (detail instanceof RegExp) assert.match(verdict.detail, detail);
	else assert.equal(verdict.detail, detail);
}
const at = (label, change) => ({ mutate: (now, next) => now === label && change(next) });

test('a row changing a key of another category is outside its scope', async () => {
	await fails(
		at('Shortcuts Clear', (next) => {
			next.config['metrics.stray'] = '1';
			next.config['layout.stray'] = '1';
		}),
		/^Shortcuts Clear: outside its scope: layout\.stray, metrics\.stray/
	);
});

test('the user key the driver does not know must survive', async () => {
	await fails(
		at('Gestures Clear', (next) => delete next.config['zz_live_unknown.keep']),
		/Gestures Clear: outside its scope: zz_live_unknown\.keep; Gestures Clear: the unknown key is gone/
	);
});

test('the outdated shortcut key must survive', async () => {
	await fails(
		at('Gestures Clear', (next) => (next.config['llm.trigger_shortcut'] = '"x"')),
		/Gestures Clear: the outdated key is gone/
	);
});

const onlyTap = (label, make) => ({
	backup: (now, before, tap) => (now === label ? make(before, tap) : null)
});

for (const [name, knobs, problem] of [
	['no backup', onlyTap('Shortcuts Clear', () => ({})), 'Shortcuts Clear: 0 configuration backups'],
	[
		'two backups',
		onlyTap('Shortcuts Clear', (before) => ({
			'config.backup-a': before,
			'config.backup-b': before
		})),
		'Shortcuts Clear: 2 configuration backups'
	],
	[
		'an inexact backup',
		onlyTap('Shortcuts Clear', (before) => ({ 'config.backup-z': `${before} ` })),
		'Shortcuts Clear: the backup config.backup-z is not the exact earlier file'
	],
	[
		'an inexact tap-hold backup',
		onlyTap('Tap-Holds Clear', (before, tap) => ({
			'config.backup-t': before,
			'tap_hold.backup-t': `${tap}#`
		})),
		'Tap-Holds Clear: the backup tap_hold.backup-t is not the exact earlier file'
	]
])
	test(`a change with ${name} is reported`, async () => {
		await fails(knobs, problem);
	});

test('with no tap_hold.toml yet the backup holds the empty source', async () => {
	const knobs = onlyTap('Tap-Holds Restore', (before) => ({
		'config.backup-t': before,
		'tap_hold.backup-t': 'not empty'
	}));
	await fails(
		knobs,
		'Tap-Holds Restore: the backup tap_hold.backup-t is not the exact earlier file'
	);
});

test('a dialog left open after a row is reported', async () => {
	await fails(
		{ dialog: (label) => (label === 'Metrics Restore' ? 'dialogs=W' : undefined) },
		'Metrics Restore: a dialog stays open: dialogs=W'
	);
});

test('a Restore that does not return the same keys is reported, the AI preview excepted', async () => {
	await fails(
		at('Shortcuts Restore again', (next) => {
			next.config['shortcuts.extra'] = '1';
			delete next.config['shortcuts.on'];
		}),
		'Shortcuts: Restore after Clear differs from Restore: shortcuts.extra, shortcuts.on'
	);
	const { verdict } = await runCheck(
		ID,
		scopeWorld(at('Hotstrings Restore again', (next) => delete next.config[AI_PREVIEW]))
	);
	assert.equal(verdict.state, 'PASS', verdict.detail);
});

const unchanged = (...labels) => ({
	mutate: (now, next, state) => {
		if (!labels.includes(now)) return;
		next.config = { ...state.config };
		next.tap = state.tap;
	}
});

test('a category whose Clear and Restore change nothing is reported', async () => {
	await fails(
		unchanged('Shortcuts Clear', 'Shortcuts Restore again'),
		'Shortcuts: Clear and Restore changed nothing'
	);
});

test('a category changed by only one of the two rows is not called inert', async () => {
	await fails(
		{
			mutate: (now, next, state) => {
				if (now === 'Shortcuts Clear') next.config = { ...state.config };
				if (now === 'Shortcuts Restore again') next.config['shortcuts.more'] = '1';
			}
		},
		'Shortcuts: Restore after Clear differs from Restore: shortcuts.more'
	);
});

for (const [name, label] of [
	['Clear', 'Global Clear'],
	['Restore', 'Global Restore']
])
	test(`a global ${name} that changes nothing is reported`, async () => {
		await fails(unchanged(label), 'the global Clear or Restore changed nothing');
	});

test('the Gestures Clear must write the factory values to the private key', async () => {
	await fails(
		{ key: (label) => (label === 'Gestures Clear' ? null : privateKey()) },
		'the Gestures Clear wrote no private touchpad key'
	);
});

test('the global Clear must write the key again, on its factory values', async () => {
	const name = firstFactoryName();
	await fails(
		{ key: (label) => (label === 'Global Clear' ? null : privateKey()) },
		'the global Clear wrote no private touchpad key'
	);
	await fails(
		{ key: (label) => (label === 'Global Clear' ? privateKey([name]) : privateKey()) },
		`the global Clear left the private touchpad key off its factory values: ${name}`
	);
});

for (const [name, knobs, problem] of [
	['a rewritten personal file', { personal: 'other\n' }, 'the personal hotstrings file changed'],
	['a restart rewriting the file', { rewrite: true }, 'a restart rewrote the configuration'],
	[
		'machine touchpad values changed',
		{ registry: ['a', 'b'] },
		"the isolated driver changed the machine's touchpad registry values"
	],
	[
		'no private-key log line',
		{ logs: [] },
		'the driver never said its touchpad writes went to the private key'
	],
	['an error', { errors: ['[ERROR] z'] }, 'the log holds an error: [ERROR] z']
])
	test(`${name} is reported`, async () => {
		await fails(knobs, problem);
	});
