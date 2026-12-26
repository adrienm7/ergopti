// tools/test/test-linux-read-failures.cjs

/**
 * ==============================================================================
 * MODULE: Linux Read Loops On A Failing Read
 * DESCRIPTION:
 * Runs each shell loop that keeps a last line without a newline, with a read
 * that succeeds once and then fails as a disk or network error does.
 *
 * ROOT CAUSE ENCODED:
 * A read that fails on an error leaves its variable as it was. A loop that goes
 * on while the variable holds something then never ends: the launcher, startup,
 * renaming and removal would hang for ever.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { openCases, posixOnly } = require('./lib/planted-cases.cjs');
const { APP, plantInstallation } = require('./lib/linux-startup-installation.cjs');
const { bashExecutable } = require('../lib/host/git-bash.cjs');
const { appPath } = require('../lib/paths.cjs');

posixOnly('Linux read failures', 'its cases run the installed shell scripts');

const INSTALL = appPath('linux', 'install');
const FORMER = 'ergopti-hotstrings';
const ENDLESS = 124;
// Done, refused by a check, or refused as foreign.
const OWN_ANSWERS = [0, 1, 78];
const cases = openCases('linux read failures');
const { check, folder, plant, finish } = cases;
const sha256 = (text) => crypto.createHash('sha256').update(text).digest('hex');

// The read of one call site answers once, then fails and touches nothing.
const FAILING_READ = [
	'() {',
	'case "${FUNCNAME[1]:-main}:$*" in',
	'$TARGET) [ -z "${answered:-}" ] || return 1; answered=1 ;;',
	'esac',
	'builtin read "$@"',
	'}'
].join('\n');

/**
 * Runs bash under a time limit with that read: the loop must end, and the script
 * must still give one of its own answers.
 * @param {string[]} args Bash arguments.
 * @param {string} target "function:arguments" pattern of the failing call site.
 * @param {Object<string,string>} [env] Extra variables.
 * @param {number[]} [answers] Statuses the script may give.
 */
function assertEnds(args, target, env = {}, answers = OWN_ANSWERS) {
	const run = spawnSync('timeout', ['20', bashExecutable(), ...args], {
		encoding: 'utf8',
		env: {
			PATH: process.env.PATH,
			LANG: 'C',
			...env,
			TARGET: target,
			'BASH_FUNC_read%%': FAILING_READ
		}
	});
	assert.ifError(run.error);
	assert.notEqual(run.status, ENDLESS, `the loop at ${target} never ends`);
	assert.ok(answers.includes(run.status), `${target} gave ${run.status}: ${run.stderr}`);
}

const call = (script, name, args) => [
	'-c',
	'source "$1" || exit 90\nshift\n"$@"',
	'call',
	script,
	name,
	...args
];

/** Loops of the functions other scripts source. */
function sourced() {
	const entry = path.join(folder(), 'x.desktop');
	plant(entry, '[Desktop Entry]\nExec=/bin/bash "/a" --tray\nX-Ergopti-Startup=true\n');
	const helpers = path.join(INSTALL, 'startup', 'desktop_entry.sh');
	for (const [name, args] of [
		['ergopti_desktop_entry_owned', [entry, '/a']],
		['ergopti_desktop_entry_state', [entry, 'disabled']],
		['ergopti_desktop_entry_launcher', [entry]]
	])
		check(`${name} ends`, () => assertEnds(call(helpers, name, args), `${name}:*`));
	// A catalogue read short lacks the message asked for, which the reader refuses.
	check('loading the message catalogue ends', () =>
		assertEnds(
			call(path.join(INSTALL, 'messages.sh'), 'ergopti_msg', ['launcher.driver_missing', '/x']),
			'_ergopti_messages_load:*',
			{},
			[2]
		)
	);
}

/** The loops of start at login, run in a planted installation. */
function startAtLogin() {
	const run = (name, arrange, action, target) =>
		check(name, () => {
			const at = plantInstallation(cases);
			arrange(at);
			const script = path.join(at.driver, 'install', 'start_at_login.sh');
			assertEnds([script, action], target, at.env);
		});
	const entry = (at) =>
		plant(at.desktop, `[Desktop Entry]\nExec=/bin/bash "${at.launcher}" --session-start --tray\n`);
	run(
		'reading a user unit ends',
		(at) =>
			plant(
				path.join(at.config, 'systemd', 'user', `${APP}.service`),
				`[Service]\nExecStart=${at.launcher} --tray\n`
			),
		'status',
		'startup_unit_compatible:*'
	);
	run('rewriting an entry ends', entry, 'disable', 'write_desktop_choice:*');
	run(
		'reading the receipt ends',
		(at) => plant(at.manifest, `${sha256('x')}\tlinux/x\n`),
		'enable',
		'main:*digest relative'
	);
}

/** The loops of the public name migration. */
function publicNames() {
	const migrate = (name, target) =>
		check(name, () => {
			const home = folder();
			const prefix = path.join(home, '.local');
			const config = path.join(home, '.config');
			const former = path.join(prefix, 'bin', FORMER);
			const unit = path.join(config, 'systemd', 'user', `${FORMER}.service`);
			const entry = path.join(config, 'autostart', `${FORMER}.desktop`);
			plant(former, '#!/bin/bash\n', 0o755);
			plant(unit, `[Service]\nExecStart=/bin/bash "${former}" --tray\n`);
			plant(entry, `[Desktop Entry]\nExec=/bin/bash "${former}" --session-start --tray\n`);
			plant(
				path.join(prefix, 'lib', 'ergopti', '.ergopti-owned-files'),
				[
					[former, '@wrapper'],
					[unit, '@unit'],
					[entry, '@autostart']
				]
					.map(([file, record]) => `${sha256(fs.readFileSync(file))}\t${record}\n`)
					.join('')
			);
			assertEnds(
				[path.join(INSTALL, 'startup', 'public_names.sh'), 'rename', prefix, config],
				target
			);
		});
	migrate('writing the new unit ends', 'renamed_unit:*');
	migrate('renewing a receipt record ends', 'renew_record:*');
	migrate('rewriting the login entry ends', 'main:*line');
}

try {
	sourced();
	startAtLogin();
	publicNames();
} finally {
	finish();
}
