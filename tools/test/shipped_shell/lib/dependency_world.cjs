// tools/test/shipped_shell/lib/dependency_world.cjs

/**
 * ==============================================================================
 * MODULE: Linux Dependency World
 * DESCRIPTION:
 * A machine of each distribution, as install.sh meets it before it copies a file:
 * what it lacks, and which package brings each part. The tables are written by hand
 * from the distributions' own archives: a wrong name leaves a user without the
 * feature.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { COMMANDS, LIBRARIES, plantInstaller, text, title } = require('./install_world.cjs');

/** Each manager: the words before a package, and the package of each capability. */
const DISTRIBUTIONS = {
	apt: {
		program: 'apt-get',
		words: ['install', '-y'],
		commands: [
			...['luajit', 'libnotify-bin', 'libsecret-tools', 'sqlite3', 'openssl', 'coreutils'],
			...['xdg-utils', 'libxkbcommon-tools', 'xclip', 'wl-clipboard']
		],
		libraries: ['at-spi2-core', 'libxkbcommon0', 'libxkbcommon-x11-0', 'libx11-6', 'libx11-xcb1'],
		tray: 'libayatana-appindicator3-1',
		network: ['glib-networking', 'gsettings-desktop-schemas', 'lua-luv'],
		digest: 'libssl3t64',
		modules: { lfs: ['lua-filesystem'], posix: ['lua-posix'], lgi: ['lua-lgi'] },
		webkit: 'gir1.2-webkit2-4.1'
	},
	zypper: {
		program: 'zypper',
		words: ['--non-interactive', 'install'],
		commands: [
			...['luajit', 'libnotify-tools', 'secret-tool', 'sqlite3', 'openssl', 'coreutils'],
			...['xdg-utils', 'libxkbcommon-tools', 'xclip', 'wl-clipboard']
		],
		libraries: ['at-spi2-core', 'libxkbcommon0', 'libxkbcommon-x11-0', 'libX11-6', 'libX11-xcb1'],
		tray: 'libayatana-appindicator3-1',
		network: ['glib-networking', 'gsettings-desktop-schemas', 'luajit-luv'],
		modules: {
			lfs: ['luajit-luafilesystem', 'lua51-luafilesystem'],
			posix: ['luajit-luaposix', 'lua51-luaposix'],
			lgi: ['luajit-lgi', 'lua51-lgi']
		},
		webkit: 'typelib-1_0-WebKit2-4_1'
	},
	dnf: {
		program: 'dnf',
		words: ['install', '-y'],
		commands: [
			...['luajit', 'libnotify', 'libsecret', 'sqlite', 'openssl', 'coreutils'],
			...['xdg-utils', 'libxkbcommon-utils', 'xclip', 'wl-clipboard']
		],
		libraries: ['at-spi2-core', 'libxkbcommon', 'libxkbcommon-x11', 'libX11', 'libX11-xcb'],
		tray: 'libayatana-appindicator-gtk3',
		modules: {
			lfs: ['lua5.1-filesystem', 'compat-lua-filesystem', 'luajit2.1-filesystem'],
			posix: ['lua5.1-posix', 'compat-lua-posix', 'luajit2.1-posix'],
			lgi: ['lua-lgi-compat']
		},
		webkit: 'webkit2gtk4.1'
	},
	pacman: {
		program: 'pacman',
		words: ['-Sy', '--noconfirm'],
		commands: [
			...['luajit', 'libnotify', 'libsecret', 'sqlite', 'openssl', 'coreutils'],
			...['xdg-utils', 'libxkbcommon', 'xclip', 'wl-clipboard']
		],
		libraries: ['at-spi2-core', 'libxkbcommon', 'libxkbcommon-x11', 'libx11', 'libx11'],
		tray: 'libayatana-appindicator',
		network: ['glib-networking', 'gsettings-desktop-schemas', 'lua51-luv'],
		modules: { lfs: ['lua51-filesystem'], posix: ['lua51-posix'], lgi: ['lua51-lgi'] },
		webkit: 'webkit2gtk-4.1'
	},
	xbps: {
		program: 'xbps-install',
		words: ['-Sy'],
		commands: [
			...['LuaJIT', 'libnotify', 'libsecret', 'sqlite', 'openssl', 'coreutils'],
			...['xdg-utils', 'libxkbcommon-tools', 'xclip', 'wl-clipboard']
		],
		libraries: ['at-spi2-core', 'libxkbcommon', 'libxkbcommon-x11', 'libX11', 'libX11'],
		tray: 'libayatana-appindicator',
		modules: { lfs: ['lua51-luafilesystem'], posix: ['lua51-luaposix'], lgi: ['lua51-lgi'] },
		webkit: 'libwebkit2gtk41'
	},
	apk: {
		program: 'apk',
		words: ['add'],
		commands: [
			...['luajit', 'libnotify', 'libsecret', 'sqlite', 'openssl', 'coreutils'],
			...['xdg-utils', 'xkbcli', 'xclip', 'wl-clipboard']
		],
		libraries: ['at-spi2-core', 'libxkbcommon', 'libxkbcommon-x11', 'libx11', 'libx11'],
		tray: 'libayatana-appindicator',
		network: ['glib-networking', 'gsettings-desktop-schemas', 'lua5.1-luv'],
		modules: { lfs: ['lua5.1-filesystem'], posix: ['lua5.1-posix'], lgi: ['lua5.1-lgi'] },
		webkit: 'webkit2gtk-4.1'
	}
};

const TRAY = text('install.label_tray');
const WEBKIT = text('install.label_webkit');
const MODULE = {
	lfs: text('install.label_lfs'),
	posix: text('install.label_posix'),
	lgi: text('install.label_lgi')
};

/**
 * What each capability is brought by, in the order the installer looks for them.
 * @param {object} own One entry of DISTRIBUTIONS.
 * @returns {[string, string[]][]} The packages of a capability, the last one bringing it.
 */
function sources(own) {
	return [
		...COMMANDS.map((name, index) => [name, [own.commands[index]]]),
		...LIBRARIES.map((name, index) => [name, [own.libraries[index]]]),
		['curl', ['curl']],
		['tray', [own.tray]],
		...(own.network ? [['network', own.network]] : []),
		...(own.digest ? [['digest', [own.digest]]] : []),
		...Object.entries(own.modules),
		['webkit', [own.webkit]]
	];
}

/** The packages a machine that lacks everything asks for: one that came already is not. */
function wanted(own) {
	const there = new Set();
	const asked = [];
	for (const [name, packages] of sources(own)) {
		if (there.has(name)) continue;
		asked.push(...packages);
		for (const [other, others] of sources(own))
			if (others.at(-1) === packages.at(-1)) there.add(other);
	}
	return asked;
}

/**
 * A machine of one distribution that lacks what is named, each package bringing its part.
 * Its source has no layouts, so a run stops once the dependencies are settled.
 * @param {object} cases The open cases.
 * @param {string} name A key of DISTRIBUTIONS.
 * @param {string[]} [lacking] What is missing; everything by default.
 */
function plantMachine(cases, name, lacking) {
	const at = plantInstaller(cases);
	const own = DISTRIBUTIONS[name];
	const brings = {};
	for (const [capability, packages] of sources(own)) {
		for (const part of packages) brings[part] = brings[part] || ['nothing'];
		brings[packages.at(-1)].push(capability);
	}
	at.own = own;
	at.packages(brings);
	at.manager(own.program);
	at.stub(
		'apt-cache',
		'echo "$3:"; echo "  Installed: (none)"; echo "  Candidate: 3.0.13-0ubuntu3"'
	);
	at.lacks(...(lacking ?? sources(own).map(([capability]) => capability)));
	const layouts = 'packages/layout/layouts/catalog/common';
	fs.rmSync(path.join(at.driver, layouts, 'index.json'));
	const LAST = `${text('layout_registry.not_found', at.driver, `${at.source}/../../../${layouts}`)}\n`;
	/** Runs the installer; `settled` says whether it got past the dependencies. */
	at.settle = (args, env) => {
		const run = at.run(args, env);
		const settled = run.status === 1 && run.stderr.endsWith(LAST);
		return {
			settled,
			status: run.status,
			said: settled ? run.stderr.slice(0, -LAST.length) : run.stderr,
			page: run.stdout.split(`\n${title('install.section_files')}`)[0]
		};
	};
	/** The packages asked for, in order, each with the words of its manager. */
	at.asked = () =>
		at
			.calls('sudo')
			.filter((call) => call[0] === own.program)
			.map((call) => {
				assert.deepEqual(call.slice(1, -1), own.words);
				return call.at(-1);
			});
	return at;
}

const missing = (name, packageName) =>
	`  →  ${text('install.installing_missing', name, packageName)}`;
const already = (name) => `  ✔  ${text('install.already_installed', name)}`;
const verified = (name) => `  ✔  ${text('install.capability_verified', name)}`;
/** What the played manager prints. */
const NOISE = 'noise of the manager';

module.exports = {
	DISTRIBUTIONS,
	MODULE,
	NOISE,
	TRAY,
	WEBKIT,
	already,
	missing,
	plantMachine,
	sources,
	verified,
	wanted
};
