// tools/test/shipped_shell/install_admission.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Install Admission
 * DESCRIPTION:
 * What the driver's install.sh accepts: its options, the account, the prefix, and
 * what already stands where it would write. Whatever it refuses is refused before
 * a file is copied, a package installed or a right asked for.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { QUICK, plantInstaller, text, title } = require('./lib/install_world.cjs');
const { record, refusals } = require('./lib/install_refusal.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { desktopExec, systemdExec } = require('./lib/uninstall_world.cjs');
const { SLUG } = require('./lib/product_names.cjs');

linuxOnly('Linux Install Admission');

const cases = openCases('linux install admission');
const { check, plant, finish } = cases;
const refused = refusals(cases);
const said = (name, ...values) => `${text(name, ...values)}\n`;

function options() {
	for (const option of ['--help', '-h'])
		check(`${option} explains the options and installs nothing`, () => {
			const at = plantInstaller(cases);
			const run = at.run([option, '--unknown']);
			const line = (name, message) => `  ${name.padEnd(18)}${text(`install.${message}`)}`;
			assert.deepEqual([run.status, run.stderr], [0, '']);
			assert.equal(
				run.stdout,
				[
					...[text('install.help_usage'), '', text('install.help_options')],
					line('--no-service', 'help_no_service'),
					line('--no-deps', 'help_no_deps'),
					line('--setup-perms', 'help_setup_perms'),
					line('--prefix <dir>', 'help_prefix'),
					line('--help', 'help_help'),
					''
				].join('\n')
			);
			assert.deepEqual(at.files(), {});
		});
	refused(
		'an unknown option is refused',
		() => ({ args: ['--more'] }),
		said('install.unknown_option', '--more')
	);
	for (const args of [['--prefix'], ['--prefix', ''], ['--prefix', '--no-deps']])
		refused(
			`« ${args.join(' ')} » is refused`,
			() => ({ args, status: 64 }),
			said('uninstall.missing_prefix_value')
		);
	refused(
		'without an account folder the prefix must be named',
		() => ({ env: { HOME: undefined }, status: 64 }),
		said('uninstall.missing_prefix_value')
	);
	check('the prefix may be named instead of the account folder', () => {
		const at = plantInstaller(cases);
		const prefix = path.join(at.base, 'chosen');
		const run = at.run(['--prefix', prefix, '--no-service', '--no-deps'], {
			HOME: undefined,
			XDG_CONFIG_HOME: at.config
		});
		assert.equal(run.status, 0, run.stderr);
		assert.ok(fs.existsSync(path.join(prefix, 'bin', SLUG)));
		assert.ok(!fs.existsSync(at.prefix));
	});
}

function accounts() {
	const account = (uid, env = {}) => ({ env: { TEST_UID: uid, ...env } });
	for (const [name, given] of [
		['root alone', account('0')],
		['root for a system account', account('0', { SUDO_UID: '999' })],
		['a system account', account('999')],
		['the nobody account', account('65534')],
		['an account without a number', account('')],
		['an account that is no number', account('10x0')],
		['a caller that is no number', account('0', { SUDO_UID: 'x' })]
	])
		refused(`${name} is refused`, () => given, said('permissions.non_desktop_account'));
	check('the first account of the machine installs, whoever called it', () => {
		const at = plantInstaller(cases);
		assert.equal(at.run(['--no-deps'], { TEST_UID: '1000', SUDO_UID: '0' }).status, 0);
		const script = path.join(at.driver, 'install', 'setup_permissions.sh');
		assert.deepEqual(at.calls('sudo'), [['bash', script, '--user', '1000']]);
	});
	check('root installs for the account that called sudo', () => {
		const at = plantInstaller(cases);
		assert.equal(at.run(['--no-deps'], { TEST_UID: '0', SUDO_UID: '1001' }).status, 0);
		assert.deepEqual(at.calls('sudo'), []);
		assert.deepEqual(at.calls('setup_permissions'), [['--user', '1001']]);
	});
}

function prefixes() {
	for (const prefix of ['/', '//', '/usr', '/usr/', '/usr/local//', '/app', '/nix', '/nix/store/x'])
		refused(
			`the system folder ${prefix} is refused`,
			() => ({ args: ['--prefix', prefix] }),
			said('uninstall.system_prefix')
		);
	refused(
		'a link to a system folder is refused',
		(at) => {
			fs.symlinkSync('/usr/local', at.prefix);
		},
		said('uninstall.system_prefix')
	);
	const inCheckout = (name, arrange) =>
		refused(
			`${name} is refused`,
			(at) => {
				plant(path.join(at.home, 'keep'));
				const prefix = arrange(at);
				return prefix && { args: ['--prefix', prefix] };
			},
			(at) => record('source-checkout', at.named ?? at.prefix)
		);
	inCheckout('a prefix in a checkout', (at) => fs.mkdirSync(path.join(at.home, '.git')));
	inCheckout('a prefix in a linked worktree', (at) => plant(path.join(at.home, '.git')));
	inCheckout('a prefix beside a dangling checkout link', (at) =>
		fs.symlinkSync('nowhere', path.join(at.home, '.git'))
	);
	inCheckout('a deep prefix of a checkout', (at) => {
		fs.mkdirSync(path.join(at.home, '.git'));
		at.named = path.join(at.home, 'not', 'there', 'yet');
		return at.named;
	});
	inCheckout('a relative prefix of a checkout', (at) => {
		fs.mkdirSync(path.join(at.base, '.git'));
		at.named = 'relative';
		return at.named;
	});
	check('a prefix that turns out to be in a checkout once made is refused', () => {
		const at = plantInstaller(cases);
		fs.mkdirSync(path.join(at.home, 'work', '.git'), { recursive: true });
		const run = at.run(['--prefix', `${at.home}/absent/../work/prefix`]);
		const made = path.join(at.home, 'work', 'prefix');
		assert.deepEqual([run.status, run.stderr], [1, record('source-checkout', made)]);
		assert.deepEqual(fs.readdirSync(made), []);
	});
	for (const sign of [';', '?'])
		check(`a prefix with « ${sign} » is refused, as Lua could not load from it`, () => {
			const at = plantInstaller(cases);
			const prefix = path.join(at.home, `a${sign}b`);
			const run = at.run(['--prefix', prefix]);
			assert.deepEqual([run.status, run.stderr], [1, record('unsupported-prefix', prefix)]);
			assert.deepEqual(at.files(), {});
		});
	check('an aliased prefix is installed under its real name, its rights kept', () => {
		const at = plantInstaller(cases);
		const real = path.join(at.base, 'real');
		fs.mkdirSync(real, { mode: 0o700 });
		fs.symlinkSync(real, at.prefix);
		assert.equal(at.run(['--no-deps']).status, 0);
		assert.equal(fs.statSync(real).mode & 0o777, 0o700);
		assert.ok(
			fs.readFileSync(at.service, 'utf8').includes(systemdExec(path.join(real, 'bin', SLUG)))
		);
	});
}

function prefixFolders() {
	for (const folder of ['lib', 'bin']) {
		const parent = (at) => path.join(at.prefix, folder);
		const invalid = (at) => record('invalid-parent', parent(at));
		refused(
			`a linked ${folder} folder is refused`,
			(at) => {
				fs.mkdirSync(path.join(at.home, 'elsewhere'));
				fs.mkdirSync(at.prefix);
				fs.symlinkSync(path.join(at.home, 'elsewhere'), parent(at));
			},
			invalid
		);
		refused(
			`a file in the place of the ${folder} folder is refused`,
			(at) => plant(parent(at)),
			invalid
		);
	}
}

/** An earlier installation, or something else in its place. */
function libraries() {
	const invalid = (at) => record('invalid-library', at.library);
	refused(
		'a linked library is refused',
		(at) => {
			fs.mkdirSync(path.join(at.home, 'elsewhere'));
			fs.mkdirSync(path.dirname(at.library), { recursive: true });
			fs.symlinkSync(path.join(at.home, 'elsewhere'), at.library);
		},
		invalid
	);
	refused(
		'a dangling link in the place of the library is refused',
		(at) => {
			fs.mkdirSync(path.dirname(at.library), { recursive: true });
			fs.symlinkSync('nowhere', at.library);
		},
		invalid
	);
	refused('a file in the place of the library is refused', (at) => plant(at.library), invalid);
	const nested = (at) => path.join(at.library, 'deep', '.git');
	refused(
		'a checkout inside the library is refused',
		(at) => plant(nested(at)),
		(at) => record('source-checkout', nested(at))
	);
	refused(
		'a library that cannot be searched whole is refused',
		(at) => {
			fs.mkdirSync(at.library, { recursive: true });
			at.stub('find', 'case "$*" in *.git*) exit 1 ;; esac; exec find "$@"');
		},
		(at) => record('scan-refused', at.library)
	);
	const receipt = (at) => record('invalid-receipt', at.receipt);
	refused(
		'a folder in the place of the receipt is refused',
		(at) => fs.mkdirSync(at.receipt, { recursive: true }),
		receipt
	);
	refused(
		'a linked receipt is refused',
		(at) => {
			plant(path.join(at.library, 'real'));
			fs.symlinkSync('real', at.receipt);
		},
		receipt
	);
	refused(
		'an earlier installation that cannot take the present names stops everything',
		(at) => at.stub('public_names', 'exit 3'),
		''
	);
}

/** The commands a former installation, or another program, left. */
function launchers() {
	for (const key of ['command', 'former']) {
		const invalid = (at) => record('invalid-launcher', at[key]);
		refused(
			`a folder in the place of the ${key} is refused`,
			(at) => fs.mkdirSync(at[key], { recursive: true }),
			invalid
		);
		refused(
			`a linked ${key} is refused`,
			(at) => {
				plant(path.join(at.prefix, 'bin', 'real'));
				fs.symlinkSync('real', at[key]);
			},
			invalid
		);
		refused(
			`a ${key} of another program is refused`,
			(at) => plant(at[key], '#!/bin/bash\nexec other\n'),
			(at) => record('foreign-launcher', at[key])
		);
	}
	const INNER = 'exec bash "${INSTALL_ROOT}/bin/ergopti-hotstrings" "$@"';
	const SERVICE = 'exec bash "${DRIVER_ROOT}/install/launch.sh" --service "$@"';
	const DIRECT = 'exec luajit "${DRIVER_ROOT}/ergopti_hotstrings.lua" "$@"';
	const root = (at) => `INSTALL_ROOT=${at.library}`;
	const driver = (at) => `DRIVER_ROOT=${at.library}/linux`;
	const literal = (at) => `DRIVER_ROOT="${at.library}/linux"`;
	const plain = { name: 'case' };
	for (const [name, lines] of [
		['naming the library alone', (at) => [root(at)]],
		['naming no library', () => ['INSTALL_ROOT=/other', INNER]],
		['naming the driver alone', (at) => [driver(at)]],
		['naming no driver', () => ['DRIVER_ROOT=/other', SERVICE]]
	])
		refused(
			`a command ${name} is refused`,
			(at) => plant(at.command, `${lines(at).join('\n')}\n`),
			(at) => record('foreign-launcher', at.command),
			plain
		);
	for (const [name, lines] of [
		['of today', (at) => [root(at), INNER]],
		['of the service', (at) => [driver(at), SERVICE]],
		['of the former driver', (at) => [literal(at), DIRECT]],
		['of a direct start', (at) => [driver(at), DIRECT]]
	])
		check(`a command ${name} is replaced`, () => {
			const at = plantInstaller(cases, plain);
			plant(at.command, `${lines(at).join('\n')}\n`);
			assert.equal(at.run(QUICK).status, 0);
			assert.match(
				fs.readFileSync(at.command, 'utf8'),
				/^INSTALL_ROOT=.*\n.*bin\/ergopti-hotstrings" "\$@"$/m
			);
		});
}

/** The two entries that start the driver with the session. */
function startupEntries() {
	for (const key of ['service', 'login']) {
		const invalid = (at) => record('invalid-startup', at[key]);
		refused(
			`a folder in the place of the ${key} is refused`,
			(at) => fs.mkdirSync(at[key], { recursive: true }),
			invalid
		);
		refused(
			`a linked ${key} is refused`,
			(at) => {
				plant(`${at[key]}.real`);
				fs.symlinkSync(`${at[key]}.real`, at[key]);
			},
			invalid
		);
		refused(
			`a ${key} of another program is refused`,
			(at) => plant(at[key], '[Desktop Entry]\nExec=/bin/other\nExecStart=/bin/other\n'),
			(at) => record('foreign-startup', at[key])
		);
	}
	check('without a service the entries of others are no obstacle', () => {
		const at = plantInstaller(cases);
		plant(at.service, 'other\n');
		plant(at.login, 'other\n');
		assert.equal(at.run(QUICK).status, 0);
		assert.equal(fs.readFileSync(at.service, 'utf8'), 'other\n');
		assert.equal(fs.readFileSync(at.login, 'utf8'), 'other\n');
		assert.ok(!('@service' in at.rows()) && !('@login' in at.rows()));
	});
	for (const [name, line] of [
		['today’s command', (at) => systemdExec(at.command)],
		['the former command', (at) => `ExecStart=${at.command} --tray\n`]
	])
		check(`a service that runs ${name} is replaced`, () => {
			const at = plantInstaller(cases);
			plant(at.service, `[Service]\n${line(at)}`);
			plant(at.login, `[Desktop Entry]\nHidden=true\n${desktopExec(at.command)}`);
			assert.equal(at.run(['--no-deps']).status, 0);
			assert.match(fs.readFileSync(at.service, 'utf8'), /^Restart=no$/m);
		});
	check('a prefix no entry can spell is refused with a service alone', () => {
		const at = plantInstaller(cases);
		const prefix = path.join(at.home, 'tab\there');
		const run = at.run(['--prefix', prefix, '--no-deps']);
		assert.equal(run.status, 1);
		assert.equal(run.stderr, 'Unsupported service executable path.\n');
		assert.deepEqual(at.files(), {});
		assert.equal(at.run(['--prefix', prefix, ...QUICK]).status, 0);
	});
}

/** --setup-perms asks for the rights, and looks at nothing else. */
function permissions() {
	const lines = (name) => [
		'',
		title('install.section_permissions'),
		'',
		`  ⚠  ${text('install.security_warning_title')}`,
		`     ${text('install.security_warning_body')}`,
		...['', '', `  ⚠  ${text('install.relogin_notice')}`, ''].slice(0, name ? 4 : 9)
	];
	const script = (at) => path.join(at.driver, 'install', 'setup_permissions.sh');
	check('--setup-perms asks for the rights alone, whatever the prefix holds', () => {
		const at = plantInstaller(cases);
		plant(path.join(at.home, '.git'));
		plant(path.join(at.library, '.git'));
		fs.mkdirSync(at.receipt);
		plant(at.command, 'other\n');
		plant(at.login, 'other\n');
		fs.symlinkSync('nowhere', path.join(at.library, 'linux'));
		at.stub('public_names', 'exit 3');
		at.lacks('luajit');
		const before = at.files();
		const run = at.run(['--setup-perms'], { TEST_UID: '999' });
		assert.deepEqual([run.status, run.stderr], [0, '']);
		assert.equal(run.stdout, lines().join('\n'));
		assert.deepEqual(at.files(), before);
		assert.deepEqual(at.calls('sudo'), [['bash', script(at), '--user', '999']]);
		assert.deepEqual(at.calls('setup_permissions'), [['--user', '999']]);
	});
	check('it needs no account folder', () => {
		const at = plantInstaller(cases);
		assert.equal(at.run(['--setup-perms'], { HOME: undefined }).status, 0);
	});
	for (const key of ['lib', 'bin'])
		check(`a linked ${key} folder is no obstacle to the rights`, () => {
			const at = plantInstaller(cases);
			fs.mkdirSync(at.prefix);
			fs.symlinkSync('nowhere', path.join(at.prefix, key));
			assert.equal(at.run(['--setup-perms']).status, 0);
		});
	check('without sudo the desktop asks', () => {
		const at = plantInstaller(cases);
		at.lacks('sudo');
		fs.symlinkSync('/usr/bin/bash', path.join(at.base, 'bash'));
		at.stub('pkexec', 'exit 0');
		assert.equal(at.run(['--setup-perms']).status, 0);
		assert.deepEqual(at.calls('pkexec'), [['/bin/bash', script(at), '--user', '1000']]);
	});
	for (const uid of ['1000', '0'])
		check(`rights refused to ${uid} are told by the status`, () => {
			const at = plantInstaller(cases);
			at.stub('setup_permissions', 'exit 77');
			const run = at.run(['--setup-perms'], { TEST_UID: uid });
			assert.equal(run.status, 77);
			assert.ok(!run.stdout.includes(text('install.relogin_notice')));
		});
	check('root without a caller asks for itself, which the helper refuses', () => {
		const at = plantInstaller(cases);
		assert.equal(at.run(['--setup-perms'], { TEST_UID: '0' }).status, 0);
		assert.deepEqual(at.calls('setup_permissions'), [['--user', '0']]);
	});
}

try {
	options();
	accounts();
	prefixes();
	prefixFolders();
	libraries();
	launchers();
	startupEntries();
	permissions();
} finally {
	finish();
}
