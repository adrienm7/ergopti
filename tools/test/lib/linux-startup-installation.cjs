// tools/test/lib/linux-startup-installation.cjs

/**
 * ==============================================================================
 * MODULE: Planted Linux Login Startup
 * DESCRIPTION:
 * Plants an installation of each kind that start_at_login.sh knows, with the
 * system folders it names moved below the case's own folder and systemctl
 * stubbed, and runs the script in it.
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

const INSTALL = appPath('linux', 'install');
const HANG_BOUND_MS = 30000;
const APP = products.name('app', 'slug');

const SYSTEMCTL = [
	'printf "%s\\n" "$*" >> "$CALL_LOG"',
	'case "$*" in',
	'*is-enabled*) exit "${IS_ENABLED:-1}" ;;',
	'*" show "*) [ -z "${SHOW_REFUSE:-}" ] || exit 1',
	'	printf "%b" "${SHOW:-FragmentPath=$FRAGMENT\\nDropInPaths=\\n}" ;;',
	'*list-unit-files*) printf "%s %s enabled\\n" "${LISTED:-none.service}" "${UNIT_STATE:-disabled}" ;;',
	'*disable*) exit "${DISABLE_STATUS:-0}" ;;',
	'esac'
].join('\n');

/**
 * Where each kind of installation puts its driver, below the case folder.
 * @param {string} kind Installation kind.
 * @returns {{driver: string, launcher: ?string, desktop: string}}
 */
function layout(kind) {
	const standalone = ['prefix', 'lib', 'ergopti', 'linux'];
	return {
		standalone: {
			driver: standalone,
			launcher: `prefix/bin/${APP}`,
			desktop: `${APP}-standalone`
		},
		former: {
			driver: standalone,
			launcher: 'prefix/bin/ergopti-hotstrings',
			desktop: 'ergopti-hotstrings'
		},
		package: { driver: ['usr', 'lib', 'ergopti'], launcher: null, desktop: `${APP}` },
		appimage: {
			driver: ['appdir', 'usr', 'linux'],
			launcher: 'My.AppImage',
			desktop: 'ergopti-appimage'
		},
		source: { driver: ['checkout', 'linux'], launcher: null, desktop: 'ergopti-source' },
		unknown: { driver: ['somewhere', 'linux'], launcher: null, desktop: 'none' }
	}[kind];
}

/**
 * Copies the scripts into a driver folder, system paths moved below the case.
 * @param {string} base Case folder.
 * @param {string} driver Planted driver root.
 */
function plantScripts(plant, base, driver) {
	const moved = fs
		.readFileSync(path.join(INSTALL, 'start_at_login.sh'), 'utf8')
		.replaceAll('/usr/lib/ergopti ]', `"${base}/usr/lib/ergopti" ]`)
		.replaceAll('/usr/bin/', `${base}/usr/bin/`)
		.replaceAll('/etc/xdg/', `${base}/etc/xdg/`);
	plant(path.join(driver, 'install', 'start_at_login.sh'), moved);
	for (const name of [
		'messages.sh',
		'config_home.sh',
		'startup/desktop_entry.sh',
		'startup/public_names.sh'
	])
		plant(path.join(driver, 'install', name), fs.readFileSync(path.join(INSTALL, name), 'utf8'));
	fs.cpSync(
		appPath('linux', '_generated', 'shell_messages'),
		path.join(driver, '_generated', 'shell_messages'),
		{ recursive: true }
	);
}

/**
 * Plants one installation.
 * @param {string} [kind] Installation kind.
 * @param {string} [name] Name of the case folder's own folder.
 * @returns {Object} Its paths and helpers.
 */
function plantInstallation({ folder, plant }, kind = 'standalone', name = 'case') {
	const base = folder(name);
	const shape = layout(kind);
	const driver = path.join(base, ...shape.driver);
	plantScripts(plant, base, driver);
	if (shape.launcher) plant(path.join(base, shape.launcher), 'launcher\n', 0o755);
	if (kind === 'source') {
		plant(path.join(driver, 'install', 'ergopti-hotstrings'), 'launcher\n', 0o755);
		plant(path.join(driver, '..', '_shared', 'core', 'i18n', 'data', 'locales', 'en.json'));
	}
	const stubs = path.join(base, 'stubs');
	const at = {
		base,
		driver,
		stubs,
		config: path.join(base, 'config'),
		launcher: shape.launcher && path.join(base, shape.launcher),
		manifest: path.join(driver, '..', '.ergopti-owned-files'),
		desktop: path.join(base, 'config', 'autostart', `${shape.desktop}.desktop`),
		env: {
			HOME: base,
			XDG_CONFIG_HOME: path.join(base, 'config'),
			LANG: 'C',
			CALL_LOG: path.join(base, 'calls'),
			PATH: `${stubs}:/usr/bin:/bin`,
			...(kind === 'appimage' && {
				ERGOPTI_APPIMAGE_FILE: path.join(base, 'My.AppImage'),
				ERGOPTI_APPIMAGE_DIR: path.join(base, 'appdir')
			})
		}
	};
	at.stub = (program, body) => plant(path.join(stubs, program), `#!/bin/bash\n${body}\n`, 0o755);
	at.stub('systemctl', SYSTEMCTL);
	at.run = (action, env = {}) => {
		const script = path.join(driver, 'install', 'start_at_login.sh');
		const result = spawnSync(bashExecutable(), [script, ...(action ? [action] : [])], {
			cwd: base,
			encoding: 'utf8',
			env: { ...at.env, ...env },
			timeout: HANG_BOUND_MS
		});
		assert.ifError(result.error);
		return result;
	};
	// Reading the state succeeds and says nothing beside it.
	at.state = (env) => {
		const run = at.run('status', env);
		assert.deepEqual([run.status, run.stderr], [0, '']);
		return run.stdout.trim();
	};
	at.entry = () => fs.readFileSync(at.desktop, 'utf8');
	at.calls = () => (fs.existsSync(at.env.CALL_LOG) ? fs.readFileSync(at.env.CALL_LOG, 'utf8') : '');
	return at;
}

/** A desktop entry this menu could have written for a launcher. */
const managed = (launcher, extra = '') =>
	`[Desktop Entry]\nType=Application\nExec=/bin/bash "${launcher}" --session-start --tray\nX-Ergopti-Startup=true\n${extra}`;

/**
 * Asserts a change that was refused: status, record, nothing written.
 * @param {Object} at Installation.
 * @param {Object} run Result.
 * @param {RegExp} record What stderr says.
 */
function assertRefused(at, run, record) {
	assert.equal(run.status, 78, run.stderr);
	assert.match(run.stderr, record);
	assert.ok(!fs.existsSync(at.desktop) || fs.lstatSync(at.desktop).isSymbolicLink() === false);
}

module.exports = { APP, assertRefused, managed, plantInstallation };
