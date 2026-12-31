// tools/test/shipped_shell/install_packages.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Install Packages
 * DESCRIPTION:
 * install.sh on a machine of each distribution that lacks everything, or nothing:
 * which package it asks for, in which order, and what the user reads meanwhile.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const {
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
} = require('./lib/dependency_world.cjs');
const { COMMANDS, LIBRARIES, plantInstaller, text, title } = require('./lib/install_world.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');

linuxOnly('Linux Install Packages');

const cases = openCases('linux install packages');
const { check, finish } = cases;

/** What the user reads when everything is there, and when everything had to come. */
function transcripts() {
	const page = (lines, module, tray, webkit) =>
		[
			'',
			title('install.section_dependency_check', 'dev'),
			...lines,
			'',
			title('install.section_tray'),
			...tray,
			'',
			title('install.section_lua_deps'),
			...module,
			`  → ${text('install.lua_deps_done')}`,
			...webkit,
			''
		].join('\n');
	const modules = ['lfs', 'posix', 'lgi'];
	check('a complete machine is asked for nothing', () => {
		const at = plantMachine(cases, 'apt', []);
		const { settled, said, page: read } = at.settle();
		assert.deepEqual([settled, said], [true, '']);
		const module = (name) => `  ✔  ${text('install.lua_module_installed', name, MODULE[name])}`;
		const all = [...COMMANDS, ...LIBRARIES, 'curl'].map(already);
		assert.equal(read, page(all, modules.map(module), [already(TRAY)], [already(WEBKIT)]));
		assert.deepEqual(at.asked(), []);
	});
	check('a bare machine reads each package as it comes', () => {
		const at = plantMachine(cases, 'apt');
		const { settled, said, page: read } = at.settle();
		assert.deepEqual([settled, said], [true, '']);
		const brings = new Map(sources(at.own));
		const one = (name) => [missing(name, brings.get(name)[0]), NOISE, verified(name)];
		const module = (name) => [
			`  →  ${text('install.lua_module_trying', name, brings.get(name)[0])}`,
			`  ✔  ${text('install.lua_module_verified', name, MODULE[name])}`
		];
		assert.equal(
			read,
			page(
				[...COMMANDS, ...LIBRARIES, 'curl'].flatMap(one),
				// Three packages for the network and one for the digest come first.
				[NOISE, NOISE, NOISE, NOISE, ...modules.flatMap(module)],
				[missing(TRAY, at.own.tray), NOISE, verified(TRAY)],
				[missing(WEBKIT, at.own.webkit), NOISE, verified(WEBKIT)]
			)
		);
	});
	check('the version of a checkout is named', () => {
		const at = plantInstaller(cases, { checkout: true });
		at.stub('node', 'echo 1.2.3');
		assert.ok(at.run().stdout.includes(title('install.section_dependency_check', '1.2.3')));
		const [[option, , file]] = at.calls('node');
		assert.deepEqual([option, path.resolve(file)], ['-p', path.join(at.source, 'package.json')]);
	});
	check('--no-deps asks for nothing, even on a bare machine', () => {
		const at = plantMachine(cases, 'apt');
		const { settled, said, page: read } = at.settle(['--no-deps']);
		assert.deepEqual([settled, said], [true, '']);
		assert.equal(read, `\n${title('install.section_deps_skipped')}\n`);
		assert.deepEqual(at.asked(), []);
	});
}

/** Every package of every distribution. */
function distributions() {
	const LOST = `archive-digest-unavailable: ${text('install.archive_digest_unavailable')}\n`;
	for (const [name, own] of Object.entries(DISTRIBUTIONS)) {
		check(`${name}: a bare machine gets every package, once each, through sudo`, () => {
			// Fedora and Void have no package for the network: it must be there.
			const at = plantMachine(cases, name);
			if (!own.digest) at.lacks('digest');
			const { settled, said } = at.settle();
			// Where no package is named for the digest, that is told and not fatal.
			assert.deepEqual([settled, said], [true, own.digest ? '' : LOST]);
			assert.deepEqual(at.asked(), wanted(own));
		});
		check(`${name}: two parts of one package are asked for apart when one alone lacks`, () => {
			const last = LIBRARIES.at(-1);
			const at = plantMachine(cases, name, [LIBRARIES[1], last]);
			assert.ok(at.settle().settled);
			assert.deepEqual(at.asked(), [own.libraries[1], own.libraries.at(-1)]);
		});
		if (!own.network)
			check(`${name}: no package brings the network to a release bundle`, () => {
				const at = plantMachine(cases, name, ['network']);
				const { status, said } = at.settle();
				const NONE = text('install.proxy_no_provider', name);
				assert.deepEqual([status, said], [1, `proxy-backend-unavailable: ${NONE}\n`]);
				assert.deepEqual(at.asked(), []);
			});
	}
	check('root needs no sudo', () => {
		const at = plantMachine(cases, 'apt', ['xclip']);
		assert.ok(at.settle([], { TEST_UID: '0', SUDO_UID: '1000' }).settled);
		assert.deepEqual(at.calls('sudo'), []);
		assert.deepEqual(at.calls('apt-get'), [['install', '-y', 'xclip']]);
	});
	const names = ['apt', 'zypper', 'dnf', 'pacman', 'xbps', 'apk'];
	for (const [index, name] of names.entries())
		check(`${name} is used before the managers after it`, () => {
			const at = plantMachine(cases, name, ['sqlite3']);
			for (const other of names.slice(index + 1)) at.stub(DISTRIBUTIONS[other].program, 'exit 99');
			assert.ok(at.settle().settled);
			assert.deepEqual(at.asked(), [DISTRIBUTIONS[name].commands[3]]);
		});
}

try {
	transcripts();
	distributions();
} finally {
	finish();
}
