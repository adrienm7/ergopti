// tools/test/shipped_shell/install_provisioning.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Install Provisioning
 * DESCRIPTION:
 * install.sh verifies what a package manager says it brought. What the driver
 * cannot do without stops the installation before a file is copied; what it can do
 * without is told, and never fatal.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { DISTRIBUTIONS, MODULE, TRAY, WEBKIT, plantMachine } = require('./lib/dependency_world.cjs');
const { text } = require('./lib/install_world.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');

linuxOnly('Linux Install Provisioning');

const cases = openCases('linux install provisioning');
const { check, finish } = cases;

/** A dependency the driver cannot do without. */
function requirements() {
	const stops = (name, arrange, said, asked = []) =>
		check(name, () => {
			const at = arrange();
			const run = at.settle();
			assert.equal(run.said, said);
			assert.ok(!run.settled && run.status !== 0);
			assert.deepEqual(at.asked(), asked);
			assert.deepEqual(at.files(), {}, 'no file is copied');
			assert.deepEqual(at.calls('setup_permissions'), []);
		});
	const cross = (name, ...values) => `  ✗  ${text(name, ...values)}\n`;
	const unknown = (...lacking) => {
		const at = plantMachine(cases, 'apt', lacking);
		fs.rmSync(path.join(at.tools, 'apt-get'));
		return at;
	};
	stops(
		'a command no manager can bring is told, with what to do',
		() => unknown('xclip'),
		cross('install.no_package_for_command', 'unknown', 'xclip') +
			`     ${text('install.install_manually_hint')}\n`
	);
	stops(
		'a library no manager can bring is told',
		() => unknown('libX11.so.6'),
		cross('install.no_package_for_library', 'unknown', 'libX11.so.6')
	);
	stops(
		'a network no manager can bring is told',
		() => unknown('network'),
		`proxy-backend-unavailable: ${text('install.proxy_no_provider', 'unknown')}\n`
	);
	for (const [kind, part, packageName, message] of [
		['command', 'xclip', 'xclip', 'command_still_missing'],
		['library', 'libX11.so.6', 'libx11-6', 'library_still_missing']
	]) {
		stops(
			`a package that brings no ${kind} is not believed`,
			() => {
				const at = plantMachine(cases, 'apt', [part]);
				at.packages({ [packageName]: 'other' });
				return at;
			},
			cross(`install.${message}`, packageName, part),
			[packageName]
		);
		stops(
			`a ${kind} whose package fails stops there`,
			() => {
				const at = plantMachine(cases, 'apt', [part]);
				fs.rmSync(path.join(at.base, 'packages', packageName));
				return at;
			},
			'',
			[packageName]
		);
	}
	const NETWORK = DISTRIBUTIONS.apt.network;
	stops(
		'packages that bring no network are not believed',
		() => {
			const at = plantMachine(cases, 'apt', ['network']);
			at.packages({ 'lua-luv': 'other' });
			return at;
		},
		`proxy-backend-unavailable: ${text('install.proxy_runtime_missing')}\n`,
		NETWORK
	);
	stops(
		'a network package that fails stops there',
		() => {
			const at = plantMachine(cases, 'apt', ['network']);
			fs.rmSync(path.join(at.base, 'packages', NETWORK[0]));
			return at;
		},
		'',
		NETWORK.slice(0, 1)
	);
}

/** libcrypto has two package names on the apt systems: the local index decides. */
function digests() {
	const LOST = `archive-digest-unavailable: ${text('install.archive_digest_unavailable')}\n`;
	const policy = (name, script, asked, lost = asked.length === 0) =>
		check(name, () => {
			const at = plantMachine(cases, 'apt', ['digest']);
			at.packages({ libssl3: 'digest' });
			if (script === null) fs.rmSync(path.join(at.tools, 'apt-cache'));
			else at.stub('apt-cache', script);
			const run = at.settle([], { LC_ALL: 'C.UTF-8' });
			assert.deepEqual([run.settled, run.said], [true, lost ? LOST : '']);
			assert.deepEqual(at.asked(), asked);
		});
	const second = (first, more = '') =>
		`[ "$LC_ALL" = C ] && [ "$1 $2" = "policy --" ] || exit 1\ncase "$3" in libssl3t64) ${first} ;; *) echo "  Candidate: 3.0.2-0ubuntu1.18" ;; esac${more}`;
	policy(
		'a package without a candidate gives way to the next',
		second('echo "  Candidate: (none)"'),
		['libssl3']
	);
	policy('a package the index does not know gives way to the next', second(':'), ['libssl3']);
	policy(
		'the first package with a candidate is taken',
		second('echo "  Candidate: 3.0.13-0ubuntu3"'),
		['libssl3t64']
	);
	policy('no candidate at all is told', 'echo "  Candidate: (none)"', []);
	policy('an index that fails is not guessed', second('echo "  Candidate: 1"; exit 1'), []);
	policy('without an index nothing is guessed', null, []);
	for (const [name, answer] of [
		['two candidates', 'echo "  Candidate: 1"; echo "  Candidate: 2"'],
		['an answer without a candidate', 'echo "  Installed: 1"'],
		['a candidate with more words', 'echo "  Candidate: 1 more"'],
		['a candidate that is no version', 'echo "  Candidate: x1"'],
		['a candidate with a strange letter', 'echo "  Candidate: 1é"']
	])
		policy(`${name} is not guessed`, second(answer), []);
	check('a package that brings no digest is told', () => {
		const at = plantMachine(cases, 'apt', ['digest']);
		at.packages({ libssl3t64: 'other' });
		const run = at.settle();
		assert.deepEqual([run.settled, run.said], [true, LOST]);
	});
	check('a digest package that fails is told', () => {
		const at = plantMachine(cases, 'apt', ['digest']);
		fs.rmSync(path.join(at.base, 'packages', 'libssl3t64'));
		at.hook('apt-get', `: > '${at.base}/have/digest'`);
		const run = at.settle();
		assert.deepEqual([run.settled, run.said], [true, LOST], 'a failed manager is not believed');
	});
}

/** What the driver can do without: told, never fatal. */
function comforts() {
	const warns = (name, lacking, arrange, said) =>
		check(name, () => {
			const at = plantMachine(cases, 'apt', lacking);
			arrange(at);
			const run = at.settle();
			assert.deepEqual([run.settled, run.said], [true, said]);
		});
	const warning = (name, ...values) => `  ⚠  ${text(name, ...values)}\n`;
	const alone = (at) => fs.rmSync(path.join(at.tools, 'apt-get'));
	const gone = (packageName) => (at) => fs.rmSync(path.join(at.base, 'packages', packageName));
	for (const [part, label, packageName] of [
		['tray', TRAY, 'libayatana-appindicator3-1'],
		['webkit', WEBKIT, 'gir1.2-webkit2-4.1']
	]) {
		warns(
			`a ${part} no manager can bring is told`,
			[part],
			alone,
			warning('install.no_known_package', label, 'unknown')
		);
		warns(
			`a ${part} whose package fails is told`,
			[part],
			gone(packageName),
			warning('install.unavailable_after_install', label, packageName)
		);
	}
	for (const module of ['lfs', 'posix', 'lgi']) {
		warns(
			`a module ${module} no manager can bring is told`,
			[module],
			alone,
			warning('install.lua_module_no_package', module, MODULE[module], 'unknown')
		);
		warns(
			`a module ${module} whose package fails is told`,
			[module],
			gone(DISTRIBUTIONS.apt.modules[module][0]),
			warning('install.lua_module_degraded', module, MODULE[module])
		);
	}
	check('the packages of a module are tried until one works', () => {
		const at = plantMachine(cases, 'dnf', ['lfs']);
		at.packages({ 'lua5.1-filesystem': 'other', 'compat-lua-filesystem': 'lfs' });
		assert.ok(at.settle().settled);
		assert.deepEqual(at.asked(), ['lua5.1-filesystem', 'compat-lua-filesystem']);
	});
}

try {
	requirements();
	digests();
	comforts();
} finally {
	finish();
}
