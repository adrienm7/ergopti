// tools/test/lib/linux-launch-installation.cjs

/**
 * ==============================================================================
 * MODULE: Planted Linux Launcher
 * DESCRIPTION:
 * Plants a driver around install/launch.sh, with the daemon, the helpers it
 * starts and every system program stubbed, and runs it. The package folder and
 * the notifier it names are moved below the case's own folder.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { bashExecutable } = require('../../lib/host/git-bash.cjs');
const { appPath } = require('../../lib/paths.cjs');
const products = require('../../lib/product/products.cjs');

const DRIVER = appPath('linux');
const APP = products.name('app', 'slug');
const HANG_BOUND_MS = 30000;

// Every stub records its call; the daemon records what it was started with.
const RECORD = 'printf "%s %s\\n" "$(basename "$0")" "$*" >> "$CALLS"';
const DAEMON = [
	'#!/bin/bash',
	'{ printf "ARG=%s\\n" "${@:2}"; env | grep -E "^(ERGOPTI_[A-Z_]+)=" | sort; } > "$DAEMON_SEEN"'
].join('\n');
const PROGRAMS = {
	systemctl:
		'case "$2" in is-active) exit "${IS_ACTIVE:-1}" ;; show-environment) exit "${NO_MANAGER:-0}" ;; esac',
	// The account's groups, then those of this process, which sg widens.
	id: 'case "$*" in -u) echo 7 ;; "-nG 7") echo "${ACCOUNT_GROUPS-input uinput}" ;; -nG) echo $(cat "$STATE/groups" 2>/dev/null) ${PROCESS_GROUPS-input uinput} ;; esac',
	pkexec: ':',
	sg: 'echo "$1" >> "$STATE/groups"\nexec /bin/sh -c "$3"'
};

/**
 * Where each layout puts the driver below the case folder.
 * @param {string} layout "standalone", "package" or "checkout".
 * @returns {string[]} Path segments.
 */
function driverSegments(layout) {
	return {
		standalone: ['prefix', 'lib', 'ergopti', 'linux'],
		package: ['usr', 'lib', 'ergopti'],
		checkout: ['checkout', 'linux']
	}[layout];
}

/**
 * Copies the launcher and what it sources, system paths moved below the case.
 * @param {Function} plant Writes one file.
 * @param {string} base Case folder.
 * @param {string} driver Planted driver root.
 */
function plantScripts(plant, base, driver) {
	const launcher = fs
		.readFileSync(path.join(DRIVER, 'install', 'launch.sh'), 'utf8')
		.replaceAll(
			'"$DRIVER_ROOT" = /usr/lib/ergopti ]',
			`"$DRIVER_ROOT" = "${base}/usr/lib/ergopti" ]`
		)
		.replaceAll('/usr/bin/notify-send', `"${base}/notify-send"`);
	plant(path.join(driver, 'install', 'launch.sh'), launcher);
	for (const name of ['messages.sh', 'config_home.sh'])
		plant(
			path.join(driver, 'install', name),
			fs.readFileSync(path.join(DRIVER, 'install', name), 'utf8')
		);
	const common = path.join('core', 'fs', 'engine', 'common_folder.sh');
	plant(path.join(driver, common), fs.readFileSync(path.join(DRIVER, common), 'utf8'));
	fs.cpSync(
		path.join(DRIVER, '_generated', 'shell_messages'),
		path.join(driver, '_generated', 'shell_messages'),
		{ recursive: true }
	);
	plant(
		path.join(driver, '_generated', 'launch_timings.sh'),
		'ERGOPTI_USER_QUIT_DEADLINE_MS=1000\nERGOPTI_QUIT_HANDSHAKE_MARGIN_MS=1000\n'
	);
	for (const name of ['compositor_focus.sh', 'start_at_login.sh', 'startup/public_names.sh'])
		plant(
			path.join(driver, 'install', name),
			`echo "${path.basename(name)} $*" >> "$CALLS"\nexit "\${HELPER_STATUS:-0}"\n`
		);
	plant(path.join(driver, 'install', 'setup_permissions.sh'), 'exit 0\n');
	for (const name of ['uinput/99-ergopti-uinput.rules', 'uinput/ergopti-uinput.conf'])
		plant(path.join(driver, 'install', name), 'rule\n');
}

/**
 * Plants one installation.
 * @param {{folder: Function, plant: Function}} cases The test's cases.
 * @param {string} [layout] Where the driver is.
 * @param {string} [name] Name of the case folder's own folder.
 * @returns {Object} Its paths and helpers.
 */
function plantLauncher({ folder, plant }, layout = 'standalone', name = 'case') {
	const base = folder(name);
	const driver = path.join(base, ...driverSegments(layout));
	plantScripts(plant, base, driver);
	const at = {
		base,
		driver,
		stubs: path.join(base, 'stubs'),
		runtime: path.join(base, 'run'),
		seen: path.join(base, 'daemon'),
		calls: path.join(base, 'calls'),
		lock: path.join(base, 'run', APP, 'ergopti.lock'),
		script: path.join(driver, 'install', 'launch.sh')
	};
	for (const directory of [at.runtime, at.stubs, path.join(base, 'state')]) fs.mkdirSync(directory);
	at.stub = (program, body) => {
		if (body === null) return fs.rmSync(path.join(at.stubs, program));
		plant(path.join(at.stubs, program), `#!/bin/bash\n${RECORD}\n${body}\n`, 0o755);
	};
	for (const [program, body] of Object.entries(PROGRAMS)) at.stub(program, body);
	plant(path.join(at.stubs, 'luajit'), `${DAEMON}\n`, 0o755);
	// Real tools the launcher needs, none of which is a program it looks up to decide.
	for (const program of [
		'bash',
		'basename',
		'dirname',
		'install',
		'flock',
		'timeout',
		'grep',
		'sort',
		'env',
		'cat',
		'rm',
		'cp',
		'mkdir',
		'mktemp',
		'chmod'
	])
		fs.symlinkSync(`/usr/bin/${program}`, path.join(at.stubs, program));
	at.env = {
		PATH: at.stubs,
		HOME: base,
		LANG: 'C',
		XDG_RUNTIME_DIR: at.runtime,
		CALLS: at.calls,
		STATE: path.join(base, 'state'),
		DAEMON_SEEN: at.seen
	};
	at.run = (args, env = {}, before = '') => {
		const result = spawnSync(
			bashExecutable(),
			['-c', `${before}\nexec /bin/bash "$0" "$@"`, at.script, ...args],
			{ encoding: 'utf8', env: { ...at.env, ...env }, timeout: HANG_BOUND_MS }
		);
		assert.ifError(result.error);
		return result;
	};
	at.started = () => fs.existsSync(at.seen);
	// What the daemon was started with: its arguments and its ERGOPTI variables.
	at.daemon = () => {
		assert.ok(at.started(), 'the daemon was not started');
		const lines = fs.readFileSync(at.seen, 'utf8').split('\n').filter(Boolean);
		const args = lines.filter((line) => line.startsWith('ARG=')).map((line) => line.slice(4));
		const env = Object.fromEntries(
			lines
				.filter((line) => !line.startsWith('ARG='))
				.map((line) => [line.slice(0, line.indexOf('=')), line.slice(line.indexOf('=') + 1)])
		);
		return { args: args.filter((arg) => arg !== ''), env };
	};
	at.called = (program) =>
		fs.existsSync(at.calls)
			? fs
					.readFileSync(at.calls, 'utf8')
					.split('\n')
					.filter((line) => line.startsWith(`${program} `))
			: [];
	return at;
}

module.exports = { APP, plantLauncher };
