// tools/test/shipped_shell/install_providers.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Install Providers
 * DESCRIPTION:
 * Where install.sh looks for what it needs: a package manager outside the PATH, a
 * GNOME extension of the system, a luv that only some systems must build. An
 * account without HOME used to stop half way on GNOME, on a name without a value.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { plantFedoraCheckout } = require('./lib/fedora_world.cjs');
const { plantInstaller } = require('./lib/install_world.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');

linuxOnly('Linux Install Providers');

const cases = openCases('linux install providers');
const { check, plant, finish } = cases;
const EXTENSION = 'appindicatorsupport@rgcjonas.gmail.com';
const NO_SERVICE = ['--no-service'];

/** Package managers of root alone, and systems that build no luv. */
function managers() {
	for (const folder of ['sbin', 'usrSbin'])
		check(`a package manager in the ${folder} of root is found`, () => {
			const at = plantInstaller(cases);
			at.lacks('lfs');
			plant(path.join(at[folder], 'apk'), '#!/bin/sh\nexit 0\n', 0o755);
			at.packages({ 'lua5.1-filesystem': 'lfs' });
			at.manager('apk-of-root');
			at.stub(
				'sudo',
				`[ "$1" != apk ] || exec '${at.tools}/apk-of-root' "$@"; PATH='${at.env.PATH}' exec "$@"`
			);
			const run = at.run(NO_SERVICE);
			assert.equal(run.status, 0, run.stderr);
			assert.deepEqual(at.calls('sudo')[0], ['apk', 'add', 'lua5.1-filesystem']);
		});
	const BRINGS = {
		zypper: 'luajit-luv',
		pacman: 'lua51-luv',
		apk: 'lua5.1-luv'
	};
	for (const [manager, luv] of Object.entries(BRINGS))
		check(`${manager} brings luv to a checkout, which builds none`, () => {
			const at = plantInstaller(cases, { checkout: true });
			at.lacks('network');
			at.manager(manager);
			at.packages({ 'glib-networking': 'x', 'gsettings-desktop-schemas': 'x', [luv]: 'network' });
			const run = at.run(NO_SERVICE);
			assert.equal(run.status, 0, run.stderr);
			assert.deepEqual(at.calls('build_native_luv'), []);
		});
	for (const manager of ['xbps-install', null])
		check(
			`a checkout without a known luv (${manager ?? 'no manager'}) says so and builds none`,
			() => {
				const at = plantInstaller(cases, { checkout: true });
				at.lacks('network');
				if (manager) at.manager(manager);
				const run = at.run(NO_SERVICE);
				assert.equal(run.status, 1);
				assert.ok(run.stderr.startsWith('proxy-backend-unavailable: '), run.stderr);
				assert.deepEqual(at.calls('build_native_luv'), []);
			}
		);
}

/** The luv a checkout builds on Fedora. */
function builds() {
	const probe = (answer) =>
		`case "$1" in *runtime_probe.lua) printf '%s\\n' "\${LUA_CPATH-none}" >> "$HOME/paths"; ${answer} ;; esac`;
	check('a build that gives nothing is refused, even when luv is found elsewhere', () => {
		const at = plantFedoraCheckout(cases);
		at.stub('build_native_luv', 'exit 0');
		at.hook('luajit', probe('[ "${LUA_CPATH-none}" = none ] || exit 0'));
		const run = at.run(NO_SERVICE);
		assert.deepEqual([run.status, run.stderr], [1, '']);
		assert.deepEqual(fs.readFileSync(path.join(at.home, 'paths'), 'utf8'), 'none\n');
	});
	check('the modules of the system stay beside the luv that was built', () => {
		const at = plantFedoraCheckout(cases);
		at.hook('luajit', probe('[ "${LUA_CPATH-none}" = none ] || exit 0'));
		assert.equal(at.run(NO_SERVICE).status, 0);
		const [[stage]] = at.calls('build_native_luv');
		const paths = fs.readFileSync(path.join(at.home, 'paths'), 'utf8').split('\n');
		assert.deepEqual(paths.slice(0, 2), ['none', `${stage}/?.so;;;`]);
	});
}

/** The tray of GNOME needs an extension. */
function extensions() {
	const plantGnome = () => {
		const at = plantInstaller(cases);
		at.stub('gnome-extensions', '[ "$1" != enable ] || exit 1');
		at.env.XDG_CURRENT_DESKTOP = 'GNOME';
		return at;
	};
	const place = `gnome-shell/extensions/${EXTENSION}/metadata.json`;
	check('an account without HOME is installed on GNOME too', () => {
		const at = plantGnome();
		const run = at.run(['--prefix', at.prefix, ...NO_SERVICE], { HOME: undefined });
		assert.equal(run.status, 0, run.stderr);
		assert.ok(!run.stderr.includes('unbound'), run.stderr);
		assert.ok(fs.existsSync(at.command));
	});
	check('an extension of the system is told from one that is missing', () => {
		const said = [false, true].map((there) => {
			const at = plantGnome();
			if (there) plant(path.join(at.shares[0], place));
			const run = at.run(NO_SERVICE);
			assert.equal(run.status, 0, run.stderr);
			return run.stderr;
		});
		assert.notEqual(said[0], said[1]);
		const second = plantGnome();
		plant(path.join(second.shares[1], place));
		assert.equal(second.run(NO_SERVICE).stderr, said[1]);
	});
}

try {
	managers();
	builds();
	extensions();
} finally {
	finish();
}
