// tools/test/shipped_shell/lib/uninstall_world.cjs

/**
 * ==============================================================================
 * MODULE: Linux Uninstall World
 * DESCRIPTION:
 * Plants a complete installation, standalone or as a package, in a case's own
 * folder and runs its uninstall.sh. The PATH holds the plain tools the script
 * needs and the stand-ins of the case, nothing else of this host: no systemd, no
 * package manager, no dialog and no secret service unless a case plants one.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { bashExecutable } = require('../../../lib/host/git-bash.cjs');
const { appPath } = require('../../../lib/paths.cjs');
const { SLUG: APP } = require('./product_names.cjs');
const { HANG_BOUND_MS } = require('../../lib/hang-bound.cjs');
const { openStandIns, quote } = require('./moved_script.cjs');
const { filesBelow } = require('./planted_files.cjs');

// The rights of what a case plants, and of what the script writes, are not the host's.
process.umask(0o022);

const LINUX = appPath('linux');
const HELPERS = [
	'startup/desktop_entry.sh',
	'messages.sh',
	'config_home.sh',
	'ownership_schema.sh'
];
const PROGRAMS = [
	...['bash', 'cat', 'cp', 'dirname', 'find', 'flock', 'grep', 'install', 'ln', 'mkdir'],
	...['mktemp', 'rm', 'sha256sum', 'sleep', 'stat', 'env']
];
const RECEIPT = '.ergopti-owned-files';

const digestOf = (file) => createHash('sha256').update(fs.readFileSync(file)).digest('hex');

/** The English sentence of one message, its {1} filled. */
function sentence(name, argument) {
	const catalogue = path.join(LINUX, '_generated', 'shell_messages', 'en.msg');
	const line = fs
		.readFileSync(catalogue, 'utf8')
		.split('\n')
		.find((row) => row.startsWith(`uninstall.${name}=`));
	return `${line.slice(line.indexOf('=') + 1).replace('{1}', () => argument)}\n`;
}

/** Copies uninstall.sh and its helpers, the package folder moved below the case. */
function plantScripts(plant, driver, packaged) {
	const text = fs
		.readFileSync(path.join(LINUX, 'uninstall.sh'), 'utf8')
		.replaceAll('/usr/lib/ergopti ]', `${quote(packaged)} ]`);
	plant(path.join(driver, 'uninstall.sh'), text);
	for (const name of HELPERS)
		plant(
			path.join(driver, 'install', name),
			fs.readFileSync(path.join(LINUX, 'install', name), 'utf8')
		);
	plant(
		path.join(driver, '_generated', 'shell_messages', 'en.msg'),
		fs.readFileSync(path.join(LINUX, '_generated', 'shell_messages', 'en.msg'), 'utf8')
	);
}

/** Runs one function of the desktop entry helper. */
function spelled(name, launcher) {
	const helper = path.join(LINUX, 'install', 'startup', 'desktop_entry.sh');
	const run = spawnSync(bashExecutable(), ['-c', `. "$1"; ${name} "$2"`, 'x', helper, launcher], {
		encoding: 'utf8'
	});
	if (run.status !== 0) throw new Error(run.stderr);
	return run.stdout;
}

/** What both kinds of installation share: the programs, the environment, a run. */
function openWorld({ folder, plant }, driver) {
	const base = folder('case with space');
	const standIns = openStandIns(base);
	const programs = path.join(base, 'programs');
	fs.mkdirSync(programs);
	for (const program of PROGRAMS)
		fs.symlinkSync(`/usr/bin/${program}`, path.join(programs, program));
	const home = path.join(base, 'home');
	const packaged = path.join(base, 'usr', 'lib', 'ergopti');
	fs.mkdirSync(home);
	const at = {
		...standIns,
		base,
		home,
		config: path.join(home, '.config'),
		driver: driver ? path.join(base, ...driver) : packaged,
		env: {
			HOME: home,
			LANG: 'C',
			PATH: `${standIns.tools}:${programs}`,
			XDG_RUNTIME_DIR: path.join(base, 'runtime')
		}
	};
	fs.mkdirSync(at.env.XDG_RUNTIME_DIR);
	plantScripts(plant, at.driver, packaged);
	at.spawn = (args, env = {}) => {
		const given = { ...at.env, ...env };
		for (const [key, value] of Object.entries(given)) if (value === undefined) delete given[key];
		const script = path.join(at.driver, 'uninstall.sh');
		const result = spawnSync(bashExecutable(), [script, ...args], {
			cwd: base,
			encoding: 'utf8',
			env: given,
			timeout: HANG_BOUND_MS
		});
		if (result.error) throw result.error;
		return result;
	};
	return at;
}

/**
 * Plants an installation a package manager owns.
 * @param {{folder: Function, plant: Function}} cases The open cases.
 */
function plantPackage(cases) {
	const at = openWorld(cases, null);
	at.script = path.join(at.driver, 'uninstall.sh');
	at.entry = path.join(at.config, 'autostart', `${APP}.desktop`);
	return at;
}

/**
 * Plants a standalone installation and its receipt.
 * @param {{folder: Function, plant: Function}} cases The open cases.
 * @param {{command?: string}} [options] The launcher's name, today's or the former one.
 */
function plantStandalone(cases, { command = APP } = {}) {
	const at = openWorld(cases, ['home', 'the prefix', 'lib', 'ergopti', 'linux']);
	const { plant } = cases;
	at.prefix = path.join(at.home, 'the prefix');
	at.library = path.dirname(at.driver);
	at.wrapper = path.join(at.prefix, 'bin', command);
	at.receipt = path.join(at.library, RECEIPT);
	at.lua = path.join(at.driver, 'ergopti_hotstrings.lua');
	at.locale = path.join(at.library, '_shared', 'core', 'i18n', 'data', 'locales', 'en.json');
	at.unit = path.join(at.config, 'systemd', 'user', `${APP}.service`);
	at.formerUnit = path.join(at.config, 'systemd', 'user', 'ergopti-hotstrings.service');
	at.login = path.join(at.config, 'autostart', `${APP}-standalone.desktop`);
	at.formerLogin = path.join(at.config, 'autostart', 'ergopti-hotstrings.desktop');
	plant(path.join(at.driver, 'install', 'compositor_focus.sh'), 'exit 0\n');
	plant(at.lua);
	plant(at.locale);
	const rooted = spawnSync(bashExecutable(), ['-c', 'printf %q "$1"', 'x', at.library], {
		encoding: 'utf8'
	}).stdout;
	at.quotedLibrary = rooted;
	plant(
		at.wrapper,
		`#!/bin/bash\nINSTALL_ROOT=${rooted}\nexec bash "\${INSTALL_ROOT}/bin/ergopti-hotstrings" "$@"\n`,
		0o755
	);
	at.owned = new Map([
		['linux/ergopti_hotstrings.lua', at.lua],
		['_shared/core/i18n/data/locales/en.json', at.locale],
		[command === APP ? '@command' : '@wrapper', at.wrapper]
	]);
	/** Writes the receipt of the files as they are now, then more rows. */
	at.record = (more = '') =>
		fs.writeFileSync(
			at.receipt,
			[...at.owned].map(([name, file]) => `${digestOf(file)}\t${name}\n`).join('') + more
		);
	/** Plants a file the receipt lists. */
	at.own = (name, file, body) => {
		plant(file, body);
		at.owned.set(name, file);
		at.record();
	};
	at.record();
	at.run = (args = ['--yes'], env = {}) => at.spawn(['--prefix', at.prefix, ...args], env);
	/** Every file and link of the home, with what each holds. */
	at.files = () => filesBelow(at.home);
	return at;
}

module.exports = {
	APP,
	digestOf,
	plantPackage,
	plantStandalone,
	sentence,
	desktopExec: (launcher) => spelled('ergopti_desktop_exec', launcher),
	systemdExec: (launcher) => spelled('ergopti_systemd_exec', launcher)
};
