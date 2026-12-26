// tools/test/test-linux-desktop-entry.cjs

/**
 * ==============================================================================
 * MODULE: Linux Desktop Entry Reading And Writing
 * DESCRIPTION:
 * Runs the functions of install/startup/desktop_entry.sh, which startup,
 * renaming and removal share: a path written into an Exec or ExecStart line
 * must decode back to the same path, and an entry is read as GLib reads it.
 *
 * FEATURES & RATIONALE:
 * 1. Each layer is decoded here from its specification, so an escape the writer
 *    drops or doubles gives another path.
 * 2. Ownership decides what may be rewritten or removed: doubt means no.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { openCases, posixOnly } = require('./lib/planted-cases.cjs');
const { bashExecutable } = require('../lib/host/git-bash.cjs');
const { appPath } = require('../lib/paths.cjs');

posixOnly('Linux desktop entry', 'its paths hold characters Windows refuses');

const SCRIPT = appPath('linux', 'install', 'startup', 'desktop_entry.sh');
const HANG_BOUND_MS = 30000;
const { check, folder, plant, finish } = openCases('linux desktop entry');

/**
 * Calls one function of the script.
 * @param {string} name Function name.
 * @param {string[]} args Its arguments.
 * @param {Object<string,string>} [env] Extra variables.
 * @returns {{status: number, stdout: string, stderr: string}}
 */
function call(name, args, env = {}) {
	const result = spawnSync(
		bashExecutable(),
		['-c', 'source "$1" || exit 90\nshift\n"$@"', 'call', SCRIPT, name, ...args],
		{ encoding: 'utf8', env: { PATH: process.env.PATH, ...env }, timeout: HANG_BOUND_MS }
	);
	assert.ifError(result.error);
	return { status: result.status, stdout: result.stdout, stderr: result.stderr };
}

/**
 * Plants one entry file.
 * @param {string} body Its bytes.
 * @returns {string} Its path.
 */
function entry(body) {
	const file = path.join(folder(), 'x.desktop');
	plant(file, body);
	return file;
}

/**
 * Decodes one escaping layer strictly: every character the layer reserves must
 * arrive as one of its escapes, and nothing else may follow an escape mark.
 * @param {string} text Encoded text.
 * @param {RegExp} token One escape, or one character allowed as it is.
 * @param {Object<string,string>} escapes What each escape stands for.
 * @returns {string} Decoded text.
 */
function decode(text, token, escapes) {
	const tokens = text.match(new RegExp(token, 'g')) ?? [];
	assert.equal(tokens.join(''), text, `not escaped: ${text}`);
	return tokens.map((part) => escapes[part] ?? part).join('');
}

/** Decodes a desktop Exec line to its quoted program path. */
function execPath(line) {
	// The string value layer first, then the quoted argument of Exec.
	const value = decode(line.replace(/^Exec=/, ''), /\\\\|[^\\]/, { '\\\\': '\\' });
	const quoted = /"(.*)"/.exec(value)[1];
	return decode(quoted, /\\["`$\\]|%%|[^"`$\\%]/, {
		'\\"': '"',
		'\\`': '`',
		'\\$': '$',
		'\\\\': '\\',
		'%%': '%'
	});
}

/** Decodes a systemd ExecStart line to its quoted program path. */
function unitPath(line) {
	return decode(/"(.*)"/.exec(line)[1], /\\["\\]|\$\$|%%|[^"$\\%]/, {
		'\\"': '"',
		'\\\\': '\\',
		$$: '$',
		'%%': '%'
	});
}

const AWKWARD = [
	'/a b/c',
	'/q"uote',
	"/d'ot",
	'/do$llar',
	'/back`tick',
	'/per%cent',
	'/back\\slash'
];

/** What is written decodes back to the same path. */
function writing() {
	for (const launcher of AWKWARD)
		check(`${launcher} survives both writers`, () => {
			const desktop = call('ergopti_desktop_exec', [launcher]);
			assert.equal(desktop.status, 0, desktop.stderr);
			assert.match(desktop.stdout, /^Exec=\/bin\/bash ".*" --session-start --tray\n$/);
			assert.equal(execPath(desktop.stdout.trimEnd()), launcher);
			const unit = call('ergopti_systemd_exec', [launcher]);
			assert.match(unit.stdout, /^ExecStart=\/bin\/bash ".*" --tray\n$/);
			assert.equal(unitPath(unit.stdout.trimEnd()), launcher);
		});
	check('a path holding a line break or a tab is refused by both', () => {
		for (const launcher of ['/a\nb', '/a\rb', '/a\tb'])
			for (const name of ['ergopti_desktop_exec', 'ergopti_systemd_exec']) {
				const run = call(name, [launcher]);
				assert.deepEqual([run.status, run.stdout], [64, ''], name);
				assert.match(run.stderr, /Unsupported/);
			}
	});
	const direct = { ERGOPTI_DESKTOP_DIRECT_EXEC: 'true' };
	check('a direct executable is written as it is', () => {
		const run = call('ergopti_desktop_exec', ['/a b.AppImage'], direct);
		assert.deepEqual(
			[run.status, run.stdout],
			[0, 'Exec="/a b.AppImage" --session-start --tray\n']
		);
	});
	check('a direct executable admits no character a layer would rewrite', () => {
		for (const launcher of ['/a"b', '/a\\b', '/a$b', '/a`b', '/a%b']) {
			const run = call('ergopti_desktop_exec', [launcher], direct);
			assert.deepEqual([run.status, run.stdout], [64, ''], launcher);
		}
	});
}

/** Whether an entry's main command is this launcher's. */
function ownership() {
	const owned = (body, launcher = '/opt/app') =>
		call('ergopti_desktop_entry_owned', [entry(body), launcher]).status;
	const command = 'Exec=/opt/app --tray\n';
	check('one primary group with one command of this launcher is owned', () => {
		assert.equal(owned(`[Desktop Entry]\n${command}`), 0);
		assert.equal(owned(`[Desktop Entry]\n${command}[Desktop Action A]\nExec=/other\n`), 0);
	});
	check('no group, two groups, no command or two commands are not owned', () => {
		for (const body of [
			command,
			`[Desktop Entry]\n${command}[Desktop Entry]\n`,
			`[Desktop Entry]\n[Desktop Entry]\n${command}`,
			'[Desktop Entry]\nName=x\n',
			`[Desktop Entry]\n${command}${command}`
		])
			assert.equal(owned(body), 1, JSON.stringify(body));
	});
	check('a binary or absent file is not owned', () => {
		assert.equal(owned(`[Desktop Entry]\n${command}# \0\n`), 1);
		assert.equal(call('ergopti_desktop_entry_owned', ['/absent', '/opt/app']).status, 1);
	});
	check('a launcher no entry can spell owns nothing', () => {
		assert.equal(owned('[Desktop Entry]\nExec=/a\tb --tray\n', '/a\tb'), 1);
	});
	check('a file that cannot be read is not text', () => {
		assert.equal(call('ergopti_desktop_entry_textual', ['/absent']).status, 1);
		const bin = folder();
		plant(path.join(bin, 'tr'), '#!/bin/bash\nexit 1\n', 0o755);
		const run = spawnSync(
			bashExecutable(),
			[
				'-c',
				'set -o pipefail\nsource "$1"\nPATH="$2:$PATH"\nergopti_desktop_entry_textual "$3"',
				'x',
				SCRIPT,
				bin,
				entry('')
			],
			{ encoding: 'utf8', timeout: HANG_BOUND_MS }
		);
		assert.equal(run.status, 1, run.stderr);
	});
}

/** The switches of the primary group, as GLib reads them. */
function switches() {
	const is = (wanted, body) => call('ergopti_desktop_entry_state', [entry(body), wanted]).status;
	const main = (body) => `[Desktop Entry]\n${body}`;
	check('a disabled entry is read however it is spelled', () => {
		for (const body of [
			main('Hidden=true\n'),
			main('  Hidden  =  1  \n'),
			main('X-GNOME-Autostart-enabled=false\r\n'),
			main('X-GNOME-Autostart-enabled=0'),
			`# first\n${main('Hidden=true\n')}`,
			main('Hidden=true\nHidden\n'),
			main('Name=x\nHidden=true\n')
		])
			assert.equal(is('disabled', body), 0, JSON.stringify(body));
	});
	check('another group or a later value does not disable it', () => {
		for (const body of [
			main('Name=x\n'),
			main('[Desktop Action A]\nHidden=true\n'),
			main('Hidden=true\nHidden=false\n'),
			'Hidden=true\n'
		])
			assert.equal(is('disabled', body), 1, JSON.stringify(body));
	});
	check('the managed mark is read on its own, and no other question has an answer', () => {
		assert.equal(is('managed', main('X-Ergopti-Startup=true\n')), 0);
		assert.equal(is('managed', main('X-Ergopti-Startup=1\n')), 0);
		assert.equal(is('managed', main('Hidden=true\n')), 1);
		assert.equal(is('enabled', main('X-Ergopti-Startup=true\n')), 1);
	});
}

/** The launcher a managed entry names. */
function namedLauncher() {
	const mark = 'X-Ergopti-Startup=true';
	const named = (body) => {
		const run = call('ergopti_desktop_entry_launcher', [entry(body)]);
		return [run.status, run.stdout];
	};
	const main = (command, tail = `\n${mark}\n`) => `[Desktop Entry]\n${command}${tail}`;
	check('the path of a managed entry is printed, in each form this file writes', () => {
		for (const body of [
			main('Exec=/bin/bash "/opt/a b" --session-start --tray'),
			main('Exec=/bin/bash "/opt/a b" --tray'),
			main('Exec="/opt/a b" --session-start --tray  '),
			`  [Desktop Entry]  \r\n  Exec = /bin/bash "/opt/a b" --tray\r\n  ${mark}\r\n`,
			`[Desktop Entry]\n${mark}\nExec=/bin/bash "/opt/a b" --tray`,
			main('Exec=/bin/bash "/opt/a b" --tray', `\n${mark}\n[Desktop Action A]\nExec=other\n`)
		])
			assert.deepEqual(named(body), [0, '/opt/a b\n'], JSON.stringify(body));
	});
	check('nothing is printed for an entry that cannot be decided', () => {
		for (const body of [
			main('Exec=/bin/bash "/opt/a" --tray', '\n'),
			main('Exec=/bin/bash "/opt/a%%b" --tray'),
			main('Exec=/opt/a --tray'),
			main('Exec=/bin/bash "/opt/a" --tray\nExec=/bin/bash "/opt/a" --tray'),
			`[Desktop Action A]\nExec=/bin/bash "/opt/a" --tray\n[Desktop Entry]\n${mark}\n`
		])
			assert.deepEqual(named(body), [1, ''], JSON.stringify(body));
	});
}

try {
	writing();
	ownership();
	switches();
	namedLauncher();
} finally {
	finish();
}
