// tools/test/mutation/tools/maintainer-live/checks-migrations.test.js

/**
 * ==============================================================================
 * MODULE: Live Checks, Migrations And A Quit During A Write
 * DESCRIPTION:
 * An old configuration must be backed up exactly, climb to the current version
 * once and keep what the user wrote; a Quit during a write waits and tells.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { assertPass, assertVerdict, runCheck } from './lib/expect.cjs';

/** A number declared `name = N` in a shared file. */
const declared = (name, ...parts) =>
	Number(
		new RegExp(`^${name}\\s*=\\s*(\\d+)`, 'm').exec(
			fs.readFileSync(repoPaths.abs('ergoptia.shared', ...parts), 'utf8')
		)[1]
	);
const CONFIG = 'autohotkey/config.toml';
const TAP = 'autohotkey/tap_hold.toml';

const TAP_VERSION = declared('current_version', 'tap_hold', 'data', 'migrations.toml');
const TAP_NEW = [
	'# my tap-holds',
	'[_meta]',
	`schema_version = ${TAP_VERSION}`,
	'[tap_hold.keys.caps_lock]',
	'[tap_hold.keys.escape]',
	'time_activation_seconds = 0.42 # my own',
	''
].join('\n');

/**
 * The first boot migrates tap_hold.toml. `o` bends the migration.
 * @param {object} [o] migrated, backup(old), second (content), extra, errors.
 */
function tapWorld(o = {}) {
	let boots = 0;
	const script = {
		errors: o.errors,
		start: (session) => {
			boots += 1;
			const old = session.read(TAP);
			const backup = o.backup ? o.backup(old) : { 'tap_hold.pre-v1.toml': old };
			for (const [name, text] of Object.entries(backup)) session.write(`autohotkey/${name}`, text);
			session.write(TAP, o.migrated ?? TAP_NEW);
			return 100;
		},
		restart: (session) => {
			if (o.second) session.write(TAP, o.second);
			if (o.extra) session.write('autohotkey/tap_hold.pre-v1b.toml', 'x');
			return 200;
		}
	};
	return { script, boots: () => boots };
}
const TAP_ID = 'tap-hold-v1-migration';

test('the unstamped tap_hold.toml is migrated once, with an exact backup', async () => {
	await assertPass(
		TAP_ID,
		tapWorld(),
		`tap_hold.pre-v1.toml is the exact file; stamped v${TAP_VERSION}; second boot wrote nothing`
	);
});

const bent = (from, to) => ({ migrated: TAP_NEW.replace(from, to) });
for (const [name, o, detail] of [
	['no backup', { backup: () => ({}) }, '0 backups; a second boot made another backup'],
	[
		'two backups',
		{ backup: (old) => ({ 'tap_hold.pre-v1.toml': old, 'tap_hold.pre-v0.toml': old }) },
		'2 backups; a second boot made another backup'
	],
	[
		'an inexact backup',
		{ backup: (old) => ({ 'tap_hold.pre-v1.toml': `${old}\n` }) },
		'the backup tap_hold.pre-v1.toml is not the exact old file'
	],
	[
		'no stamp',
		bent('[_meta]\nschema_version', 'other'),
		`the stamp reads undefined, ${TAP_VERSION} expected`
	],
	['an old stamp', bent(`= ${TAP_VERSION}`, '= 0'), `the stamp reads 0, ${TAP_VERSION} expected`],
	[
		'the retired delay kept',
		bent('caps_lock]', 'caps_lock]\ntime_activation_seconds = 0.35'),
		'the retired 0.35 s delay stays'
	],
	["the user's delay dropped", bent('0.42', '0.5'), "the user's own 0.42 s delay is gone"],
	[
		"the user's key dropped",
		bent(/\[tap_hold\.keys\.escape\][^\n]*\n[^\n]*/, ''),
		"the user's own 0.42 s delay is gone; a comment is gone"
	],
	['the first comment gone', bent('# my tap-holds', ''), 'a comment is gone'],
	['the second comment gone', bent('# my own', ''), 'a comment is gone'],
	['a second rewrite', { second: `${TAP_NEW}\n` }, 'a second boot rewrote the file'],
	['a second backup', { extra: true }, 'a second boot made another backup'],
	['an error', { errors: ['[ERROR] t'] }, 'the log holds an error: [ERROR] t']
])
	test(`the tap_hold migration check fails on ${name}`, async () => {
		await assertVerdict(TAP_ID, tapWorld(o), 'FAIL', detail);
	});

const VERSION = declared('current_version', 'settings', 'data', 'config_schema', 'migrations.toml');
const KEPT = [
	'# from an old build',
	'_meta.schema_version = ' + VERSION,
	'shortcuts.keyboard.primary_g = "open_hotstrings_editor"',
	'shortcuts.keyboard.meta_e = "search_web"',
	'hotstrings.dynamic.enabled = true',
	'hotstrings.cascade_max_arrows = 5',
	'llm.trigger_shortcut = "^!a"',
	''
].join('\n');

/**
 * The first boot of the oldest config.toml. `o` bends the climb.
 * @param {object} [o] migrated, backup(old), rows, second, errors.
 */
function oldWorld(o = {}) {
	return {
		script: {
			errors: o.errors,
			start: (session) => {
				const old = session.read(CONFIG);
				const backup = o.backup ? o.backup(old) : { 'config.pre-v1.toml': old };
				for (const [name, text] of Object.entries(backup))
					session.write(`autohotkey/${name}`, text);
				session.write(CONFIG, o.migrated ?? KEPT);
				return 100;
			},
			restart: (session) => {
				if (o.second) session.write(CONFIG, o.second);
				return 200;
			},
			run: { rows: o.rows ?? 'Ctrl > G: Hotstrings Editor' }
		}
	};
}
const OLD_ID = 'old-config-migration';

test('the oldest config.toml climbs the registry and keeps every action', async () => {
	await assertPass(
		OLD_ID,
		oldWorld(),
		`config.pre-v1.toml is exact; v${VERSION}; every action and mapped value kept`
	);
});

const changed = (from, to) => ({ migrated: KEPT.replace(from, to) });
const gone = (key, want, line) => [
	`${key} lost`,
	changed(line, ''),
	`${key} reads undefined, ${want} expected`
];
for (const [name, o, detail] of [
	['no backup', { backup: () => ({}) }, '0 migration backups'],
	[
		'an inexact backup',
		{ backup: (old) => ({ 'config.pre-v1.toml': `${old} ` }) },
		'the backup config.pre-v1.toml is not the exact old file'
	],
	gone('_meta.schema_version', VERSION, `_meta.schema_version = ${VERSION}`),
	gone(
		'shortcuts.keyboard.primary_g',
		'"open_hotstrings_editor"',
		'shortcuts.keyboard.primary_g = "open_hotstrings_editor"'
	),
	gone('shortcuts.keyboard.meta_e', '"search_web"', 'shortcuts.keyboard.meta_e = "search_web"'),
	gone('hotstrings.dynamic.enabled', 'true', 'hotstrings.dynamic.enabled = true'),
	gone('hotstrings.cascade_max_arrows', '5', 'hotstrings.cascade_max_arrows = 5'),
	gone('llm.trigger_shortcut', '"^!a"', 'llm.trigger_shortcut = "^!a"'),
	[
		'the retired orders kept',
		changed('llm.', 'hotstrings.order_overrides.magickey = ["a"]\nllm.'),
		'the retired section orders stay: hotstrings.order_overrides.magickey'
	],
	['the comment gone', changed('# from an old build', ''), 'the comment is gone'],
	[
		'a row without the action',
		{ rows: 'Ctrl > G: none' },
		'the Ctrl row does not show the action: Ctrl > G: none'
	],
	['a second rewrite', { second: `${KEPT}\n` }, 'a second boot rewrote the file'],
	['an error', { errors: ['[ERROR] o'] }, 'the log holds an error: [ERROR] o']
])
	test(`the old configuration check fails on ${name}`, async () => {
		await assertVerdict(OLD_ID, oldWorld(o), 'FAIL', detail);
	});

const TOO_OLD = 'too-old-config-refused';
const REFUSED = 'config refused (unsupported)';
/** @param {object} [o] rewrite (on start / restart), backup, logs. */
function refusedWorld(o = {}) {
	return {
		script: {
			logs: o.logs ?? [REFUSED],
			start: (session) => {
				if (o.backup) session.write('autohotkey/config.pre-v1.toml', 'x');
				if (o.first) session.write(CONFIG, o.first);
				return 100;
			},
			restart: (session) => {
				if (o.second) session.write(CONFIG, o.second);
				return 200;
			}
		}
	};
}

test('a too old config.toml is refused and left byte for byte', async () => {
	await assertPass(
		TOO_OLD,
		refusedWorld(),
		'refused, exact bytes across two boots, no backup written'
	);
});

for (const [name, o, detail] of [
	['a changed file', { first: 'x' }, 'the refused file changed; a second boot changed the file'],
	['a file changed by the second boot', { second: 'x' }, 'a second boot changed the file'],
	['a backup', { backup: true }, 'a migration backup was written'],
	['no refusal in the log', { logs: [] }, 'the refusal is not in the log']
])
	test(`the refusal check fails on ${name}`, async () => {
		await assertVerdict(TOO_OLD, refusedWorld(o), 'FAIL', detail);
	});

const QUIT = 'quit-refused-during-write';
const DEADLINE = declared('user_quit_deadline_ms', 'core', 'timing', 'data', 'constants.toml');
const QUIT_LOGS = [
	'Quit waits: a global configuration writer',
	'Quit gave up waiting',
	'Quit was refused'
];

/**
 * Two drivers: the first Quit is refused under the lease, the second waits it out.
 * @param {object} [o] logs, infos, exits ([first, second] codes, null never).
 */
function quitWorld(o = {}) {
	const infos = [...(o.infos ?? ['pid=1', 'pid=1'])];
	const [first, second] = o.exits ?? [0, 0];
	return {
		script: (name) => {
			let clicks = 0;
			return {
				logs: o.logs ?? QUIT_LOGS,
				run: {
					info: () => infos.shift(),
					click: (args, session) => {
						clicks += 1;
						if (clicks === 2) session.child.exitCode = first;
					},
					lease_release: (args, session) => {
						if (name === 'quit2') session.child.exitCode = second;
					}
				}
			};
		}
	};
}
const QUIT_PASS = `refused after ${DEADLINE} ms with a notice, the driver kept serving; a later Quit and a Quit that waited both exit 0`;

test('a Quit during a write is refused with a notice and quits once free', async () => {
	await assertPass(QUIT, quitWorld(), QUIT_PASS);
});

for (const [name, o, detail] of [
	['no wait logged', { logs: QUIT_LOGS.slice(1) }, 'the wait for the writer was not logged'],
	['no give-up', { logs: [QUIT_LOGS[0], QUIT_LOGS[2]] }, 'the give-up was not logged'],
	['no notice', { logs: QUIT_LOGS.slice(0, 2) }, 'the user was not told of the refusal'],
	['an exit under the write', { infos: ['none'] }, 'the driver exited under the write'],
	[
		'an exit after the write',
		{ infos: ['pid=1', 'none'] },
		'a refused Quit still exited after the write ended'
	],
	['a second Quit ending badly', { exits: [3, 0] }, 'the second Quit ended with 3, 0 expected'],
	[
		'a second Quit never ending',
		{ exits: [null, 0] },
		'the second Quit ended with null, 0 expected'
	],
	[
		'a waiting Quit ending badly',
		{ exits: [0, 1] },
		'the Quit that waited ended with 1, 0 expected'
	],
	[
		'a waiting Quit never ending',
		{ exits: [0, null] },
		'the Quit that waited ended with null, 0 expected'
	]
])
	test(`the refused Quit check fails on ${name}`, async () => {
		await assertVerdict(QUIT, quitWorld(o), 'FAIL', detail);
	});

test('the refusal is awaited for the Quit deadline and the menu hold together', async () => {
	const { lines } = await runCheck(QUIT, quitWorld({ logs: [] }));
	assert.equal(lines.at(-1), `sleep 250 x${Math.ceil((30000 + DEADLINE) / 250)}`);
});

test('a second Quit is awaited at most 30 s', async () => {
	const { lines } = await runCheck(QUIT, quitWorld({ exits: [null, 0] }));
	assert.equal(lines.at(-1), 'sleep 100 x300');
	const late = await runCheck(QUIT, quitWorld({ exits: [0, null] }));
	assert.equal(late.lines.at(-1), 'sleep 100 x300');
});
