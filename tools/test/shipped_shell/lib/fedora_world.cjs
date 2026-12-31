// tools/test/shipped_shell/lib/fedora_world.cjs

/**
 * ==============================================================================
 * MODULE: Fedora World
 * DESCRIPTION:
 * A source checkout on Fedora, which has no luv for LuaJIT: the installer builds
 * it with the packages listed here.
 * ==============================================================================
 */

'use strict';

const { plantInstaller } = require('./install_world.cjs');

/** Where the luv that was built is installed. */
const LUV = 'linux/native_modules/luv.so';
const PACKAGES = [
	...['git', 'gcc', 'glibc-devel', 'make', 'cmake', 'pkgconf-pkg-config', 'luajit-devel'],
	...['glib-networking', 'gsettings-desktop-schemas', 'dconf']
];
/**
 * Plants a Fedora where the network works once LuaJIT finds the luv that was built.
 * @param {{folder: Function, plant: Function}} cases The open cases.
 */
function plantFedoraCheckout(cases) {
	const at = plantInstaller(cases, { checkout: true });
	at.lacks('network');
	at.manager('dnf');
	at.packages(Object.fromEntries(PACKAGES.map((name) => [name, 'x'])));
	at.hook(
		'luajit',
		`case "$1" in *runtime_probe.lua) stage="\${LUA_CPATH%%/\\?.so;*}"; [ -f "$stage/luv.so" ] && exit 0; exit 1 ;; esac`
	);
	at.asked = () =>
		at
			.calls('sudo')
			.filter((call) => call[0] === 'dnf')
			.map((call) => call.at(-1));
	return at;
}

module.exports = { LUV, PACKAGES, plantFedoraCheckout };
