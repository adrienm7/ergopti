// tools/test/test-linux-public-names.cjs

/**
 * ==============================================================================
 * MODULE: Linux Public Names Migration
 * DESCRIPTION:
 * Runs the real public_names.sh over the files install.sh left up to 1.2.x: the
 * command, the systemd user unit, its enabled link, the login entry and the
 * receipt, all named ergopti-hotstrings. The application's start at login must
 * neither be lost nor doubled, the former command must still start it, and a
 * file the application did not write must stop the migration untouched. systemd
 * itself says whether the unit is enabled, from a folder of its own.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
// The command and its systemd unit bear the application's name.
const COMMAND = require('../lib/product/products.cjs').name('app', 'slug');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const { bashExecutable } = require('../lib/host/git-bash.cjs');
const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const { provideShellMessages } = require('./lib/shell-messages-fixture.cjs');

const DRIVER = repoPaths.abs(`${repoPaths.APP_ID}.linux`);
const SCRIPT = path.join(DRIVER, 'install', 'startup', 'public_names.sh');
const FORMER = 'ergopti-hotstrings';
const ENTRY = `${COMMAND}-standalone.desktop`;
const sandbox = fs.mkdtempSync(path.join(os.tmpdir(), `${COMMAND}-public-names-`));
let count = 0;

const sha256 = (text) => crypto.createHash('sha256').update(text).digest('hex');
const isLink = (file) => fs.lstatSync(file, { throwIfNoEntry: false })?.isSymbolicLink() === true;

/**
 * Builds one standalone installation as a published installer left it.
 * @param {{unit?: string, enabled?: boolean, entry?: string, edited?: string[], exec?: string}} wanted
 *   exec: the unit's ExecStart value; edited: records whose digest is the user's no more.
 * @returns {object} The paths and helpers of this installation.
 */
function installation(wanted = {}) {
	const prefix = path.join(sandbox, `home ${++count} d'été`, '.local');
	const config = path.join(path.dirname(prefix), '.config');
	const units = path.join(config, 'systemd', 'user');
	const autostart = path.join(config, 'autostart');
	for (const folder of [
		path.join(prefix, 'bin'),
		path.join(prefix, 'lib', 'ergopti'),
		units,
		autostart
	])
		fs.mkdirSync(folder, { recursive: true });
	const at = {
		prefix,
		config,
		units,
		former: path.join(prefix, 'bin', FORMER),
		command: path.join(prefix, 'bin', `${COMMAND}`),
		formerUnit: path.join(units, `${FORMER}.service`),
		unit: path.join(units, `${COMMAND}.service`),
		formerEntry: path.join(autostart, `${FORMER}.desktop`),
		entry: path.join(autostart, ENTRY),
		manifest: path.join(prefix, 'lib', 'ergopti', '.ergopti-owned-files')
	};
	const rows = [`${sha256('x')}\tlinux/ergopti_hotstrings.lua`];
	const write = (file, text, record, mode = 0o644) => {
		fs.writeFileSync(file, text, { mode });
		rows.push(`${sha256(wanted.edited?.includes(record) ? `${text}before` : text)}\t${record}`);
	};
	write(at.former, '#!/usr/bin/env bash\necho started "$@"\n', '@wrapper', 0o755);
	if (wanted.unit !== undefined) {
		const exec = wanted.exec ?? `/bin/bash "${at.former}" --tray`;
		write(
			at.formerUnit,
			`[Unit]\nDescription=x\n${wanted.unit}[Service]\nExecStart=${exec}\n[Install]\nWantedBy=graphical-session.target\n`,
			'@unit'
		);
		if (wanted.enabled) {
			fs.mkdirSync(path.join(units, 'graphical-session.target.wants'));
			fs.symlinkSync(
				at.formerUnit,
				path.join(units, 'graphical-session.target.wants', `${FORMER}.service`)
			);
		}
	}
	if (wanted.entry !== undefined)
		write(
			at.formerEntry,
			`[Desktop Entry]\nType=Application\nExec=/bin/bash "${at.former}" --session-start --tray\n${wanted.entry}`,
			'@autostart'
		);
	fs.writeFileSync(at.manifest, `${rows.join('\n')}\n`);
	at.run = () => {
		const run = spawnSync(bashExecutable(), [SCRIPT, 'rename', prefix, config], {
			encoding: 'utf8',
			timeout: HANG_BOUND_MS
		});
		assert.equal(run.error, undefined);
		return run;
	};
	at.records = () =>
		Object.fromEntries(
			fs
				.readFileSync(at.manifest, 'utf8')
				.trimEnd()
				.split('\n')
				.map((row) => row.split('\t').reverse())
		);
	// Every file and link below the installation, with its content.
	at.snapshot = () =>
		fs
			.readdirSync(path.dirname(prefix), { recursive: true })
			.sort()
			.map((name) => {
				const file = path.join(path.dirname(prefix), name);
				if (isLink(file)) return `${name} -> ${fs.readlinkSync(file)}`;
				return fs.statSync(file).isDirectory() ? name : `${name}: ${fs.readFileSync(file, 'utf8')}`;
			});
	return at;
}

/** What systemd itself answers for the new unit, in a root of its own. */
function systemdState(at) {
	const root = path.join(sandbox, `root ${count}`);
	fs.cpSync(at.units, path.join(root, 'etc', 'systemd', 'user'), {
		recursive: true,
		verbatimSymlinks: true
	});
	const asked = spawnSync(
		'systemctl',
		[`--root=${root}`, '--global', 'is-enabled', `${COMMAND}.service`],
		{
			encoding: 'utf8'
		}
	);
	return asked.stdout.trim();
}

/** What a login starts: the units wanted by the session and the shown entries, each once. */
function loginStarts(at) {
	const started = new Set();
	const wants = path.join(at.units, 'graphical-session.target.wants');
	if (fs.existsSync(wants))
		for (const name of fs.readdirSync(wants)) started.add(fs.realpathSync(path.join(wants, name)));
	for (const name of fs.readdirSync(path.join(at.config, 'autostart'))) {
		const file = path.join(at.config, 'autostart', name);
		if (!/^Hidden=true$/m.test(fs.readFileSync(file, 'utf8'))) started.add(file);
	}
	return started.size;
}

try {
	// The unit owns the login start, and is enabled.
	let at = installation({ unit: '', enabled: true });
	assert.equal(loginStarts(at), 1);
	let run = at.run();
	assert.equal(run.status, 0, run.stderr);
	assert.match(run.stderr, /code=renamed/);
	assert.ok(
		fs.readFileSync(at.unit, 'utf8').includes(`ExecStart=/bin/bash "${at.command}" --tray`)
	);
	assert.ok(fs.lstatSync(at.formerUnit).isFile(), 'the unit the daemon may run in stays');
	assert.equal(loginStarts(at), 1, 'an enabled service stays enabled, once');
	assert.deepEqual(fs.readdirSync(path.join(at.units, 'graphical-session.target.wants')), [
		`${COMMAND}.service`
	]);
	for (const command of [at.command, at.former])
		assert.equal(spawnSync(command, ['--tray'], { encoding: 'utf8' }).stdout, 'started --tray\n');
	let records = at.records();
	assert.equal(records['@wrapper'], sha256(fs.readFileSync(at.former)));
	assert.equal(records['@command'], sha256(fs.readFileSync(at.command)));
	assert.equal(records['@service'], sha256(fs.readFileSync(at.unit)));
	assert.equal(records['@unit'], sha256(fs.readFileSync(at.formerUnit)));
	assert.ok(records['linux/ergopti_hotstrings.lua'], 'the payload records stay');
	assert.equal(systemdState(at), 'enabled');

	// Running it again changes nothing and says nothing.
	let before = at.snapshot();
	run = at.run();
	assert.deepEqual([run.status, run.stderr], [0, '']);
	assert.deepEqual(at.snapshot(), before);

	// The login entry owns the start: shown, then disabled by the user.
	for (const [entry, starts] of [
		['', 1],
		['Hidden=true\nX-Ergopti-Startup=true\n', 0]
	]) {
		at = installation({ unit: '', entry });
		assert.equal(loginStarts(at), starts);
		assert.equal(at.run().status, 0);
		assert.equal(loginStarts(at), starts, 'the choice is kept and never doubled');
		assert.ok(!fs.existsSync(at.formerEntry));
		const text = fs.readFileSync(at.entry, 'utf8');
		assert.ok(text.includes(`Exec=/bin/bash "${at.command}" --session-start --tray\n`));
		assert.ok(text.endsWith(entry), 'the rest of the entry is kept');
		assert.equal(at.records()['@login'], sha256(text));
		assert.equal(systemdState(at), 'disabled', 'a unit that starts nothing is not called enabled');
	}

	// An edited unit keeps the user's lines, and stays without a record.
	at = installation({ unit: 'ConditionHost=mine\n', edited: ['@unit'] });
	assert.equal(at.run().status, 0);
	assert.ok(fs.readFileSync(at.unit, 'utf8').includes('ConditionHost=mine\n'));
	assert.equal(at.records()['@service'], undefined);

	// An interruption after any change: the next run ends in the same state.
	const whole = installation({ unit: '', enabled: true, entry: 'Hidden=true\n' });
	const start = whole.snapshot();
	assert.equal(whole.run().status, 0);
	const relative = (snapshot, own) =>
		snapshot.map((line) => line.replaceAll(path.dirname(own.prefix), '<home>'));
	for (const keep of ['command', 'unit']) {
		at = installation({ unit: '', enabled: true, entry: 'Hidden=true\n' });
		assert.deepEqual(relative(at.snapshot(), at).length, start.length);
		fs.copyFileSync(at.former, at.command);
		if (keep === 'unit')
			fs.writeFileSync(
				at.unit,
				fs.readFileSync(at.formerUnit, 'utf8').replace(at.former, at.command)
			);
		assert.equal(at.run().status, 0, `resumed after ${keep}`);
		assert.equal(loginStarts(at), 1);
		assert.ok(at.records()['@command'], 'the command of an interrupted run is recorded');
		assert.ok(at.records()['@service'], 'and so is its unit');
	}

	// A file of somebody else stops it before the first change.
	const foreign = [
		['another command', (own) => fs.writeFileSync(own.command, '#!/bin/sh\n')],
		['another unit', (own) => fs.writeFileSync(own.unit, '[Service]\nExecStart=/bin/true\n')],
		['another entry', (own) => fs.writeFileSync(own.entry, '[Desktop Entry]\nExec=/bin/true\n')],
		[
			'a linked former unit',
			(own) => {
				fs.rmSync(own.formerUnit);
				fs.symlinkSync('/dev/null', own.formerUnit);
			}
		]
	];
	for (const [name, plant] of foreign) {
		at = installation({ unit: '', enabled: true, entry: '' });
		plant(at);
		before = at.snapshot();
		run = at.run();
		assert.equal(run.status, 78, name);
		assert.match(run.stderr, /code=foreign-/, name);
		assert.deepEqual(at.snapshot(), before, `${name}: nothing changed`);
	}
	at = installation({ unit: '', exec: '/opt/other/ergopti-hotstrings --tray' });
	before = at.snapshot();
	assert.equal(at.run().status, 78, 'the unit of another installation');
	assert.deepEqual(at.snapshot(), before);

	// Two digests that cannot be computed are both empty: that is no proof that
	// another command is this application's.
	at = installation({ unit: '' });
	fs.writeFileSync(at.command, '#!/bin/sh\n');
	// The script takes its programs from trusted folders only: a copy takes this
	// one from a folder of the test's.
	const broken = path.join(path.dirname(at.prefix), 'broken');
	fs.mkdirSync(path.join(broken, 'bin'), { recursive: true });
	fs.writeFileSync(path.join(broken, 'bin', 'sha256sum'), '#!/bin/sh\nexit 1\n', { mode: 0o755 });
	const source = fs.readFileSync(SCRIPT, 'utf8');
	assert.ok(source.includes('for folder in /usr/bin '), 'the trusted folder list moved');
	fs.writeFileSync(
		path.join(broken, 'public_names.sh'),
		source.replace('for folder in /usr/bin ', 'for folder in "$TEST_TOOLS" /usr/bin ')
	);
	fs.copyFileSync(
		path.join(path.dirname(SCRIPT), 'desktop_entry.sh'),
		path.join(broken, 'desktop_entry.sh')
	);
	before = at.snapshot();
	run = spawnSync(
		bashExecutable(),
		[path.join(broken, 'public_names.sh'), 'rename', at.prefix, at.config],
		{
			encoding: 'utf8',
			timeout: HANG_BOUND_MS,
			env: { ...process.env, TEST_TOOLS: path.join(broken, 'bin') }
		}
	);
	assert.equal(run.status, 78, `a command that cannot be compared: ${run.stderr}`);
	assert.match(run.stderr, /code=foreign-command/);
	assert.deepEqual(
		at.snapshot().filter((line) => !line.startsWith('broken')),
		before.filter((line) => !line.startsWith('broken'))
	);

	// A package's login link moves to the unit's own name; the link of a
	// standalone installation beside it is not the package's to move.
	for (const [target, moved] of [
		[`/usr/lib/systemd/user/${FORMER}.service`, true],
		[`/lib/systemd/user/${FORMER}.service`, true],
		['/srv/units/other.service', false]
	]) {
		const config = path.join(sandbox, `package ${++count}`);
		const wants = path.join(config, 'systemd', 'user', 'graphical-session.target.wants');
		fs.mkdirSync(wants, { recursive: true });
		fs.symlinkSync(target, path.join(wants, `${FORMER}.service`));
		run = spawnSync(bashExecutable(), [SCRIPT, 'package', config], {
			encoding: 'utf8',
			timeout: HANG_BOUND_MS
		});
		assert.equal(run.status, 0, run.stderr);
		assert.deepEqual(
			fs.readdirSync(wants).map((name) => `${name} -> ${fs.readlinkSync(path.join(wants, name))}`),
			[
				moved
					? `${COMMAND}.service -> /usr/lib/systemd/user/${COMMAND}.service`
					: `${FORMER}.service -> ${target}`
			]
		);
	}

	// The real launcher renames at an ordinary start, never at the first start
	// of an update: its watcher may still put the previous version back.
	for (const watched of [true, false]) {
		at = installation({ unit: '', enabled: true });
		const install = path.join(at.prefix, 'lib', 'ergopti', 'linux', 'install');
		fs.mkdirSync(path.join(install, 'startup'), { recursive: true });
		for (const name of [
			'launch.sh',
			'startup/public_names.sh',
			'startup/desktop_entry.sh',
			'config_home.sh'
		])
			fs.copyFileSync(path.join(DRIVER, 'install', name), path.join(install, name));
		fs.writeFileSync(path.join(install, 'compositor_focus.sh'), 'exit 0\n');
		provideShellMessages(install);
		const stubs = path.join(sandbox, `stubs ${count}`);
		const runtime = path.join(sandbox, `runtime ${count}`);
		fs.mkdirSync(stubs);
		fs.mkdirSync(runtime);
		fs.writeFileSync(path.join(stubs, 'luajit'), '#!/bin/sh\necho daemon\n', { mode: 0o755 });
		const env = {
			...process.env,
			HOME: path.dirname(at.prefix),
			XDG_CONFIG_HOME: at.config,
			XDG_RUNTIME_DIR: runtime,
			PATH: `${stubs}:${process.env.PATH}`
		};
		delete env.ERGOPTI_UPDATER_BOOT_READY;
		if (watched) env.ERGOPTI_UPDATER_BOOT_READY = path.join(runtime, 'ready');
		run = spawnSync(bashExecutable(), [path.join(install, 'launch.sh'), '--service'], {
			env,
			encoding: 'utf8',
			timeout: HANG_BOUND_MS
		});
		assert.equal(run.stdout, 'daemon\n', run.stderr);
		assert.equal(
			fs.existsSync(at.command),
			!watched,
			`renamed: ${!watched}, watched update: ${watched}`
		);
	}
	console.log('linux public names migration: OK');
} finally {
	fs.rmSync(sandbox, { recursive: true, force: true });
}
