// tools/test/shipped_shell/install_moments.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Install At The Wrong Moment
 * DESCRIPTION:
 * install.sh when a folder becomes a link between two of its steps, when a line
 * it writes is lost, or when an answer it needs does not come: it stops without
 * writing through the link and without publishing a receipt that misses a file.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { plantFedoraCheckout } = require('./lib/fedora_world.cjs');
const {
	QUICK,
	digestOf,
	plantInstalled,
	plantInstaller,
	text
} = require('./lib/install_world.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { quote } = require('./lib/moved_script.cjs');
const { SLUG } = require('./lib/product_names.cjs');
const { desktopExec } = require('./lib/uninstall_world.cjs');

linuxOnly('Linux Install At The Wrong Moment');

const cases = openCases('linux install at the wrong moment');
const { check, plant, finish } = cases;
const NO_SERVICE = ['--no-service'];
const PARENT = () => `${text('install.native_bin_parent_unavailable')}\n`;

/** A word of the shell that fails once, inside one function of the script. */
const failing = (word, inside, when = 'true', status = 1) => ({
	[`BASH_FUNC_${word}%%`]: `() { if [ "\${FUNCNAME[1]:-}" = ${inside} ] && ${when}; then return ${status}; fi; ${word === 'sha256sum' ? 'command' : 'builtin'} ${word} "$@"; }`
});

/** Folders that are something else after the step that made them. */
function folders() {
	const bin = (at) => quote(path.join(at.library, 'linux', 'bin'));
	const modules = (at) => quote(path.join(at.library, 'linux', 'native_modules'));
	const elsewhere = (at) => quote(path.join(at.home, 'elsewhere'));
	const swapped = (name, plantOne, args, arrange, said) =>
		check(name, () => {
			const at = plantOne();
			fs.mkdirSync(path.join(at.home, 'elsewhere'));
			arrange(at);
			const run = at.run(args);
			assert.deepEqual([run.status, run.stderr], [1, said]);
			assert.deepEqual(fs.readdirSync(path.join(at.home, 'elsewhere')), []);
			assert.ok(!fs.existsSync(at.receipt));
		});
	const bundle = () => plantInstaller(cases);
	const fedora = () => plantFedoraCheckout(cases);
	const whenMade = (at, folder, then) => {
		at.stub('install');
		at.hook('install', `[ "$*" != "-d "${folder} ] || { ${then}; exit 0; }`);
	};
	swapped(
		'a helper folder that is a dangling link after the copy is refused',
		bundle,
		QUICK,
		(at) => {
			at.stub(
				'tar',
				`tar "$@"; status=$?; case "$*" in -xf*) rm -r ${bin(at)}; ln -s nowhere ${bin(at)} ;; esac; exit "$status"`
			);
		},
		PARENT()
	);
	swapped(
		'a helper folder that is a link once made is not written through',
		bundle,
		QUICK,
		(at) => whenMade(at, bin(at), `rm -r ${bin(at)}; ln -s ${elsewhere(at)} ${bin(at)}`),
		PARENT()
	);
	swapped(
		'a helper folder that is gone once made stops without a word',
		bundle,
		QUICK,
		(at) => whenMade(at, bin(at), `rm -r ${bin(at)}`),
		''
	);
	swapped(
		'a folder of luv that is a dangling link after the helper is refused',
		fedora,
		NO_SERVICE,
		(at) => {
			at.stub('install');
			at.hook(
				'install',
				`case "$*" in "-m 755 "*/linux/bin/*) install "$@"; ln -s nowhere ${modules(at)}; exit 0 ;; esac`
			);
		},
		PARENT()
	);
	swapped(
		'a folder of luv that is a link once made is not written through',
		fedora,
		NO_SERVICE,
		(at) => whenMade(at, modules(at), `ln -s ${elsewhere(at)} ${modules(at)}`),
		PARENT()
	);
}

/** The receipt that lists what was built. */
function receipts() {
	const WRITES = 'write_native_output_manifest';
	const row = (name) => `[ "\${3:-}" = ${name} ]`;
	const lost = (name, arrange) =>
		check(`${name} stops, and the earlier receipt stays`, () => {
			const at = plantFedoraCheckout(cases);
			const env = arrange(at);
			const run = at.run(NO_SERVICE, env);
			assert.equal(run.status, 1);
			assert.ok(!fs.existsSync(at.command), 'nothing more is published');
			fs.chmodSync(at.receipt, 0o600);
			assert.ok('linux/deep/module.lua' in at.rows());
			const rows = fs.readFileSync(at.receipt, 'utf8').trimEnd().split('\n');
			assert.deepEqual(
				rows.filter((line) => !/^[0-9a-f]{64}\t/.test(line)),
				[]
			);
			const left = fs.readdirSync(at.library).filter((file) => file.includes('owned-native'));
			assert.deepEqual(left, []);
		});
	lost('a row that is not written', () => failing('printf', WRITES, row('linux/deep/module.lua')));
	lost('the row of the helper that is not written', () =>
		failing('printf', WRITES, `[[ "$1" == *archive_publication* ]]`)
	);
	lost('the row of luv that is not written', () =>
		failing('printf', WRITES, `[[ "$1" == *luv.so* ]]`)
	);
	lost('a luv that cannot be read again', () => failing('sha256sum', WRITES));
	lost('a receipt that cannot be read again', (at) => {
		at.stub('mktemp');
		at.hook('mktemp', `case "$1" in *owned-native*) chmod 200 ${quote(at.receipt)} ;; esac`);
	});
	check('a stamp that cannot be listed stops the installation', () => {
		const at = plantInstaller(cases, { checkout: true });
		at.stub('git', `echo ${quote(at.source)}`);
		at.hook('write_build_stamp', `[ "$1" = path ] || chmod 400 ${quote(at.receipt)}`);
		assert.equal(at.run(QUICK).status, 1);
		assert.ok(!fs.existsSync(at.command));
	});
}

/** The steps that end before the receipt is whole. */
function endings() {
	const KILLED = 'kill -9 $$';
	check('a stamp whose digest is cut short stops with the status of the installer', () => {
		const at = plantInstaller(cases, { checkout: true });
		at.stub('git', `echo ${quote(at.source)}`);
		at.stub('sha256sum');
		at.hook(
			'sha256sum',
			`[ "$(readlink /proc/self/fd/0)" != ${quote(path.join(at.library, '_shared', 'build_stamp.txt'))} ] || ${KILLED}`
		);
		assert.equal(at.run(QUICK).status, 1);
	});
	check('a luv that ends its reader stops with the status of the installer', () => {
		const at = plantFedoraCheckout(cases);
		at.hook(
			'luajit',
			`case "$1" in *runtime_probe.lua) [ -z "\${LUA_CPATH:-}" ] || ${KILLED}; exit 1 ;; esac`
		);
		assert.equal(at.run(NO_SERVICE).status, 1);
	});
	check('a keyboard installer that cannot be named stops with the same status', () => {
		const at = plantInstaller(cases, { checkout: true });
		assert.equal(at.run(QUICK).status, 0);
		fs.rmSync(path.join(at.programs, 'basename'));
		assert.equal(at.run(QUICK).status, 1);
	});
	check('a checkout whose folder cannot be entered builds nothing', () => {
		const at = plantFedoraCheckout(cases);
		const run = at.run(NO_SERVICE, failing('cd', '_prepare_source_network_runtime'));
		assert.deepEqual([run.status, run.stderr], [1, '']);
		assert.deepEqual(at.asked(), []);
	});
	check('a checkout whose folder is not read in time stops with the same status', () => {
		const at = plantFedoraCheckout(cases);
		// What `read` answers when TMOUT ends it.
		const late = failing('read', '_prepare_source_network_runtime', 'true', 142);
		const run = at.run(NO_SERVICE, late);
		assert.deepEqual([run.status, run.stderr], [1, '']);
		assert.deepEqual(at.asked(), []);
	});
	check('the command is listed even when its former name is gone meanwhile', () => {
		const at = plantInstaller(cases);
		at.stub('setup_permissions', `rm -- ${quote(at.former)}`);
		assert.equal(at.run(NO_SERVICE).status, 0);
		assert.equal(at.rows()['@command'], digestOf(at.command));
		assert.ok(!('@wrapper' in at.rows()));
	});
	check('a dangling stamp of the source is not written through', () => {
		const at = plantInstaller(cases, { checkout: true });
		at.stub('git', `echo ${quote(at.source)}`);
		fs.symlinkSync('nowhere', path.join(at.common, 'build_stamp.txt'));
		assert.equal(at.run(QUICK).status, 0);
		assert.ok(!fs.existsSync(path.join(at.library, '_shared', 'nowhere')));
	});
	for (const [name, when] of [
		['the library', '[[ "$2" == */ergopti ]]'],
		['the folder of a retired file', '[[ "$2" == */linux ]]']
	])
		check(`an update that cannot enter ${name} stops`, () => {
			const at = plantInstalled(cases);
			const retired = path.join(at.library, 'linux', 'retired.lua');
			plant(retired);
			const rows = fs.readFileSync(at.receipt, 'utf8');
			fs.writeFileSync(at.receipt, `${digestOf(retired)}\tlinux/retired.lua\n${rows}`);
			assert.equal(at.run(QUICK, failing('cd', 'prune_retired_payload', when)).status, 1);
			assert.ok(fs.existsSync(retired));
		});
}

/** The unit and the entry that start the driver. */
function startups() {
	const start = (at) => {
		at.stub('systemctl', 'exit 1');
		return at.run(['--no-deps']);
	};
	const OWN = 'ExecStart=';
	for (const [name, when] of [
		['the command', `[[ "\${2:-}" == ${OWN}* ]]`],
		['another line', '[ "${2:-}" = "[Service]" ]']
	])
		check(`a unit that loses ${name} keeps the earlier one`, () => {
			const at = plantInstaller(cases);
			assert.equal(start(at).status, 0);
			const before = fs.readFileSync(at.service, 'utf8');
			assert.ok(before.includes(OWN));
			const run = at.run(['--no-deps'], failing('printf', 'write_service_unit', when));
			assert.equal(run.status, 1);
			assert.equal(fs.readFileSync(at.service, 'utf8'), before);
		});
	for (const [name, key] of [
		['the unit', 'service'],
		['the entry', 'login']
	])
		check(`rights of ${name} nobody can read stop before it is replaced`, () => {
			const at = plantInstaller(cases);
			assert.equal(start(at).status, 0);
			const before = fs.readFileSync(at[key], 'utf8');
			at.stub('stat');
			at.hook('stat', `[ "\${*: -1}" != ${quote(at[key])} ] || { echo unknown; exit 0; }`);
			const run = at.run(['--no-deps']);
			assert.equal(run.status, 1);
			assert.ok(!run.stderr.includes('unknown'), run.stderr);
			assert.equal(fs.readFileSync(at[key], 'utf8'), before);
		});
	check('our service does not hide a foreign entry', () => {
		const at = plantInstaller(cases);
		assert.equal(start(at).status, 0);
		plant(at.login, '[Desktop Entry]\nExec=/other\n');
		const run = at.run(['--no-deps']);
		assert.equal(run.status, 1);
		assert.ok(run.stderr.startsWith('[install] code=foreign-startup path='), run.stderr);
	});
}

/** The start the user chose, and the rows beside it. */
function choices() {
	const MANAGED = 'X-Ergopti-Startup=true\n';
	const entry = (at, more = '') => `[Desktop Entry]\n${more}${desktopExec(at.command)}`;
	const plantEntry = (body, rows = null) => {
		const at = plantInstaller(cases);
		plant(at.login, body(at));
		if (rows) plant(at.receipt, rows(at));
		at.stub('systemctl', 'exit 0');
		return at;
	};
	const asked = (at) => at.calls('start_at_login').map(([word]) => word);
	check('an entry of the user without any receipt is kept', () => {
		const at = plantEntry(entry);
		const run = at.run(['--no-deps']);
		assert.equal(run.status, 0, run.stderr);
		assert.deepEqual(asked(at), ['status', 'enable']);
	});
	check('an entry the menu wrote is the user’s, even listed as it is', () => {
		const at = plantEntry(
			(world) => entry(world, MANAGED),
			(world) => `${digestOf(world.login)}\t@login\n`
		);
		assert.equal(at.run(['--no-deps']).status, 0);
		assert.deepEqual(asked(at), ['status', 'enable']);
	});
	check('the row of the service does not hide the one of the entry after it', () => {
		const other = 'a'.repeat(64);
		const at = plantEntry(
			(world) => entry(world, MANAGED),
			() => `${other}\t@service\n${other}\t@login\n`
		);
		assert.equal(at.run(['--no-deps']).status, 0);
		assert.equal(at.rows()['@login'], other);
	});
	for (const [name, listed] of [
		['listed', true],
		['of someone else', false]
	])
		check(`a former unit ${name} does not keep the service off the receipt`, () => {
			const at = plantEntry(
				(world) => entry(world, MANAGED),
				(world) => {
					plant(world.formerUnit, `[Service]\nExecStart=/${SLUG}\n`);
					return listed ? `${digestOf(world.formerUnit)}\t@unit\n` : '';
				}
			);
			assert.equal(at.run(['--no-deps']).status, 0);
			assert.equal(at.rows()['@service'], digestOf(at.service));
			assert.equal('@unit' in at.rows(), listed);
		});
}

try {
	folders();
	receipts();
	endings();
	startups();
	choices();
} finally {
	finish();
}
