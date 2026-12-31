// tools/test/shipped_shell/install_startup.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Install Startup
 * DESCRIPTION:
 * The last part of install.sh: the commands, the rights, and the one entry that
 * starts the driver with the session. Two owners would start two daemons, none
 * would start nothing, and a choice the user made in the menu must stay.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { QUICK: QUIET, digestOf, plantInstaller, text, title } = require('./lib/install_world.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { desktopExec, systemdExec } = require('./lib/uninstall_world.cjs');
const { DISPLAY, SLUG } = require('./lib/product_names.cjs');

linuxOnly('Linux Install Startup');

const cases = openCases('linux install startup');
const { check, plant, finish } = cases;
const QUICK = ['--no-deps'];
const mode = (file) => (fs.statSync(file).mode & 0o777).toString(8);
const SHOW = ['--user', 'show-environment'];
const ACTIVE = ['--user', 'is-active', '--quiet', 'graphical-session.target'];
const UNIT = `${SLUG}.service`;

/** The entry the installer writes. */
const entry = (at) =>
	`[Desktop Entry]\nType=Application\nName=${DISPLAY}\nComment=Expansion de texte et métriques clavier\n${desktopExec(at.command)}Terminal=false\nX-GNOME-Autostart-enabled=true\n`;
const unit = (at) => `[Service]\n${systemdExec(at.command)}Restart=no\n`;

/** The part of a page between two titles. */
const between = (page, first, last) =>
	page
		.split(`${title(`install.section_${first}`)}\n`)[1]
		.split(`\n${title(`install.section_${last}`)}`)[0]
		.trimEnd();
const services = (run) => between(run.stdout, 'services', 'focus').split('\n');
const tick = (name, ...values) => `  ✔  ${text(`install.${name}`, ...values)}`;
const warning = (name, ...values) => `  ⚠  ${text(`install.${name}`, ...values)}`;

/** No file of a publication is left half way. */
function assertNoHalfFile(at) {
	const half = Object.keys(at.files()).filter((name) =>
		/\.ergopti-(launcher|service|autostart)\./.test(name)
	);
	assert.deepEqual(half, []);
}

/** What the user reads after the copy, with and without a service. */
function pages() {
	const rights = [
		title('install.section_permissions'),
		'',
		warning('security_warning_title'),
		`     ${text('install.security_warning_body')}`,
		...['', '', warning('relogin_notice')]
	];
	const summary = (at) => [
		'',
		title('install.section_done'),
		'',
		`  ${text('install.summary_launcher', at.command)}`,
		`  ${text('install.summary_config', `${at.config}/${SLUG}/hotstrings/`)}`,
		''
	];
	const hint = (at) => [
		text('install.path_warning', path.dirname(at.command)),
		`  ${text('install.path_hint')}`,
		'    export PATH="$HOME/.local/bin:$PATH"',
		''
	];
	const copied = (at) => [
		'',
		title('install.section_files'),
		tick('launcher_installed', at.command),
		''
	];
	const focus = ['', title('install.section_focus')];
	const page = (run) => run.stdout.split(`${title('install.section_deps_skipped')}\n`)[1];
	check('an installation without a service says how to start by hand', () => {
		const at = plantInstaller(cases);
		const run = at.run(QUIET);
		assert.equal(run.status, 0, run.stderr);
		const lines = [...copied(at), ...rights, ...focus, ...summary(at), ...hint(at)];
		assert.equal(page(run), [...lines, text('install.daemon_manual'), `  ${SLUG}`, ''].join('\n'));
		assert.ok(!fs.existsSync(at.service) && !fs.existsSync(at.login));
	});
	check('an installation with a service says how to look at it', () => {
		const at = plantInstaller(cases);
		const run = at.run(QUICK, { PATH: `${path.dirname(at.command)}:${at.env.PATH}` });
		assert.equal(run.status, 0, run.stderr);
		const started = [
			'',
			title('install.section_services'),
			warning('systemd_absent'),
			tick('xdg_autostart', at.login)
		];
		const lines = [...copied(at), ...rights, ...started, ...focus, ...summary(at)];
		assert.equal(
			page(run),
			[...lines, text('install.daemon_running'), `  systemctl --user status ${SLUG}`, ''].join('\n')
		);
	});
	check('the desktop integration is installed last, and may fail', () => {
		const at = plantInstaller(cases);
		at.stub('compositor_focus', 'exit 5');
		assert.equal(at.run(QUIET).status, 0);
		assert.deepEqual(at.calls('compositor_focus'), [['install', path.join(at.library, 'linux')]]);
	});
	check('an installation whose rights are refused says so and starts nothing', () => {
		const at = plantInstaller(cases);
		at.stub('setup_permissions', 'exit 77');
		assert.equal(at.run(QUICK).status, 77);
		assert.ok(fs.existsSync(at.command) && !fs.existsSync(at.service) && !fs.existsSync(at.login));
	});
}

/** The files the installer publishes whole or not at all. */
function publications() {
	check('the published files follow the umask', () => {
		for (const [umask, command, file] of [
			['022', '755', '644'],
			['077', '700', '600']
		]) {
			const at = plantInstaller(cases);
			at.umask = umask;
			assert.equal(at.run(QUICK).status, 0);
			assert.deepEqual([at.command, at.former].map(mode), [command, command]);
			assert.deepEqual([at.service, at.login].map(mode), [file, file]);
			assert.equal(fs.readFileSync(at.service, 'utf8'), unit(at));
			assert.equal(fs.readFileSync(at.login, 'utf8'), entry(at));
		}
	});
	check('the rights the user gave to an earlier file stay', () => {
		const at = plantInstaller(cases);
		assert.equal(at.run(QUICK).status, 0);
		fs.chmodSync(at.command, 0o600);
		fs.chmodSync(at.service, 0o640);
		fs.chmodSync(at.login, 0o604);
		assert.equal(at.run(QUICK).status, 0);
		assert.deepEqual([at.command, at.service, at.login].map(mode), ['711', '640', '604']);
		assertNoHalfFile(at);
	});
	const FILES = {
		command: { half: '.ergopti-launcher.', args: QUIET },
		former: { half: '.ergopti-launcher.', args: QUIET },
		service: { half: '.ergopti-service.', args: QUICK },
		login: { half: '.ergopti-autostart.', args: QUICK }
	};
	for (const [key, { half, args }] of Object.entries(FILES)) {
		const failing = (name, arrange) =>
			check(`a ${key} that ${name} keeps the earlier one whole`, () => {
				const at = plantInstaller(cases);
				assert.equal(at.run(args).status, 0);
				const before = fs.readFileSync(at[key], 'utf8');
				arrange(at, at[key]);
				const run = at.run(args);
				assert.equal(run.status, 1, run.stderr);
				assert.equal(fs.readFileSync(at[key], 'utf8'), before);
				assertNoHalfFile(at);
			});
		const onTarget = (program, target, script) => (at, file) =>
			at.stub(
				program,
				`case "\${@: -1}" in ${target(file)}) ${script} ;; esac; exec ${program} "$@"`
			);
		const own = (file) => `'${file}'`;
		failing(
			'cannot take its rights',
			onTarget('chmod', () => `*/${half}*`, 'exit 1')
		);
		failing('cannot be put in place', onTarget('mv', own, 'exit 1'));
		failing('hides the earlier rights', onTarget('stat', own, 'exit 1'));
		failing('has rights that are none', onTarget('stat', own, 'echo 9x; exit 0'));
	}
	check('commands that cannot be written keep the earlier ones', () => {
		const at = plantInstaller(cases);
		assert.equal(at.run(QUIET).status, 0);
		const before = fs.readFileSync(at.command, 'utf8');
		at.stub('cat', 'exit 1');
		assert.equal(at.run(QUIET).status, 1);
		assert.equal(fs.readFileSync(at.command, 'utf8'), before);
		assertNoHalfFile(at);
	});
	check('an entry that cannot be written keeps the earlier one', () => {
		const at = plantInstaller(cases);
		assert.equal(at.run(QUICK).status, 0);
		at.stub(
			'cat',
			'case "$(readlink /proc/$$/fd/1)" in *autostart*) exit 1 ;; esac; exec cat "$@"'
		);
		assert.equal(at.run(QUICK).status, 1);
		assert.equal(fs.readFileSync(at.login, 'utf8'), entry(at));
		assertNoHalfFile(at);
	});
}

function unitEnds() {
	check('the last line of the unit is kept without its end', () => {
		const at = plantInstaller(cases);
		plant(path.join(at.driver, UNIT), '[Service]\nExecStart=x\nRestart=no');
		assert.equal(at.run(QUICK).status, 0);
		assert.equal(fs.readFileSync(at.service, 'utf8'), unit(at));
	});
}

/** One owner of the start, whatever systemd answers. */
function owners() {
	/** A machine whose systemctl answers as told; everything else succeeds. */
	const machine = (answers) => {
		const at = plantInstaller(cases);
		const refuse = Object.entries(answers).map(([word, status]) => `${word}) exit ${status} ;;`);
		at.stub(
			'systemctl',
			`echo noise >&2\n[ "$2" != show-environment ] || echo noise\ncase "$2" in ${refuse.join(' ')} esac`
		);
		return at;
	};
	const quiet = (run) => run.stderr.replaceAll('noise\n', '').replace('noise of bytecode\n', '');
	check('a graphical session of systemd owns the start', () => {
		const at = machine({});
		plant(at.login, entry(at));
		plant(at.receipt, `${digestOf(at.login)}\t@login\n`);
		const run = at.run(QUICK);
		assert.deepEqual([run.status, quiet(run)], [0, '']);
		assert.deepEqual(at.calls('systemctl'), [
			...[SHOW, ACTIVE, ['--user', 'daemon-reload']],
			...[
				['--user', 'enable', UNIT],
				['--user', 'restart', UNIT]
			]
		]);
		assert.deepEqual(at.calls('public_names'), [
			['rename', at.prefix, at.config],
			['retire', at.config, path.join(at.tools, 'systemctl')]
		]);
		assert.ok(!fs.existsSync(at.login), 'the other owner is gone');
		assert.deepEqual(services(run), [tick('service_started', SLUG)]);
		assert.ok('@service' in at.rows() && !('@login' in at.rows()));
	});
	for (const word of ['daemon-reload', 'enable', 'restart'])
		check(`a systemd that refuses to ${word} is told by the status`, () => {
			assert.equal(machine({ [word]: 6 }).run(QUICK).status, 6);
		});
	for (const enabled of [true, false])
		check(
			`a session without the graphical target starts by its entry (unit ${enabled ? 'on' : 'off'})`,
			() => {
				const at = machine({ 'is-active': 3, 'is-enabled': enabled ? 0 : 1 });
				const run = at.run(QUICK);
				assert.deepEqual([run.status, quiet(run)], [0, '']);
				assert.deepEqual(at.calls('systemctl'), [
					...[SHOW, ACTIVE, SHOW, ['--user', 'is-enabled', '--quiet', UNIT]],
					...(enabled ? [['--user', 'disable', UNIT]] : [])
				]);
				assert.deepEqual(services(run), [
					warning('session_without_graphical_target', at.command),
					tick('xdg_autostart', at.login)
				]);
				assert.equal(fs.readFileSync(at.login, 'utf8'), entry(at));
			}
		);
	check('without a session bus an enabled unit stays the owner', () => {
		const at = machine({ 'show-environment': 1 });
		plant(at.login, entry(at));
		plant(at.receipt, `${digestOf(at.login)}\t@login\n`);
		const run = at.run(QUICK);
		assert.deepEqual([run.status, quiet(run)], [0, '']);
		assert.deepEqual(at.calls('systemctl'), [SHOW, SHOW, ['--user', 'is-enabled', UNIT]]);
		assert.ok(!fs.existsSync(at.login));
		assert.deepEqual(services(run), [
			warning('systemd_without_bus'),
			`     ${text('install.unit_keeps_startup')}`
		]);
	});
	check('without a session bus nor an enabled unit the entry is the owner', () => {
		const at = machine({ 'show-environment': 1, 'is-enabled': 1 });
		const run = at.run(QUICK);
		assert.deepEqual([run.status, quiet(run)], [0, '']);
		assert.deepEqual(services(run), [
			warning('systemd_without_bus'),
			`     ${text('install.unit_installed_xdg_next')}`,
			tick('xdg_autostart', at.login)
		]);
		assert.equal(fs.readFileSync(at.login, 'utf8'), entry(at));
	});
}

/** An installed driver whose entry the menu, or the user, wrote. */
const plantChoice = (write, row = () => '') => {
	const at = plantInstaller(cases);
	plant(at.login, write(at));
	plant(at.receipt, row(at));
	at.stub('systemctl', 'exit 0');
	return at;
};
const asked = (at) => at.calls('start_at_login').map(([word]) => word);

/** The choice the user made in the menu. */
function choices() {
	const managed = (at, more = '') =>
		`[Desktop Entry]\nX-Ergopti-Startup=true\n${desktopExec(at.command)}${more}`;
	for (const state of ['enabled', 'disabled'])
		check(`an update keeps a start that is ${state}`, () => {
			const at = plantChoice(managed);
			at.stub('start_at_login', `[ "$1" != status ] || echo ${state}`);
			const run = at.run(QUICK);
			assert.equal(run.status, 0, run.stderr);
			assert.deepEqual(asked(at), ['status', state.replace(/d$/, '')]);
			assert.equal(fs.readFileSync(at.login, 'utf8'), managed(at));
			assert.deepEqual(at.calls('systemctl'), []);
			assert.deepEqual(services(run), ['']);
			assert.ok(!('@login' in at.rows()), 'an entry nobody listed is not claimed');
		});
	check('an entry turned off is kept off without asking', () => {
		const at = plantChoice((world) => managed(world, 'Hidden=true\n'));
		assert.equal(at.run(QUICK).status, 0);
		assert.deepEqual(asked(at), ['disable']);
	});
	check('an entry a desktop turned off is kept off', () => {
		const at = plantChoice(
			(world) => `[Desktop Entry]\n${desktopExec(world.command)}Hidden=true\n`
		);
		assert.equal(at.run(QUICK).status, 0);
		assert.deepEqual(asked(at), ['disable']);
	});
	check('a state nobody can read stops, rather than choose for the user', () => {
		const at = plantChoice(managed);
		at.stub('start_at_login', '[ "$1" != status ] || echo other');
		const run = at.run(QUICK);
		assert.equal(run.status, 1);
		assert.ok(run.stderr.endsWith(`${text('install.startup_choice_unreadable')}\n`));
		assert.deepEqual(asked(at), ['status']);
	});
	for (const [name, row] of [
		['without a receipt row', () => ''],
		['with another digest', () => `${'a'.repeat(64)}\t@login\n`],
		['whose row is another one', (at) => `${digestOf(at.login)}\t@unit\n`]
	])
		check(`an entry the user wrote, ${name}, is the user’s`, () => {
			const at = plantChoice(entry, row);
			assert.equal(at.run(QUICK).status, 0);
			assert.deepEqual(asked(at), ['status', 'enable']);
			assert.deepEqual(at.calls('systemctl'), []);
		});
	check('an entry listed twice stops before the copy', () => {
		const at = plantChoice(entry, (world) => `${digestOf(world.login)}\t@login\n`.repeat(2));
		const before = at.files();
		assert.equal(at.run(QUICK).status, 1);
		assert.deepEqual(at.files(), before);
	});
	check(
		'the row of a kept entry and of a former unit survive, the one of the service is written again',
		() => {
			const at = plantChoice(managed, () =>
				['@login', '@unit', '@service'].map((name) => `${'a'.repeat(64)}\t${name}`).join('\n')
			);
			assert.equal(at.run(QUICK).status, 0);
			const rows = at.rows();
			assert.deepEqual([rows['@login'], rows['@unit']], ['a'.repeat(64), 'a'.repeat(64)]);
			assert.equal(rows['@service'], digestOf(at.service));
			assert.equal(fs.readFileSync(at.receipt, 'utf8').split('@service').length, 2);
		}
	);
	check('the installer’s own entry, unchanged, gives way to systemd', () => {
		const at = plantChoice(entry, (world) =>
			`x\tother\n${digestOf(world.login)}\t@login`.replace('x\tother', `${'a'.repeat(64)}\t@unit`)
		);
		assert.equal(at.run(QUICK).status, 0);
		assert.deepEqual(asked(at), []);
		assert.ok(!fs.existsSync(at.login));
	});
}

/** The rows of what stands outside the library. */
function receipts() {
	check('the commands, the service and the entry are listed once, with their digest', () => {
		const at = plantInstaller(cases);
		for (let time = 0; time < 2; time++) {
			assert.equal(at.run(QUICK).status, 0);
			const names = fs.readFileSync(at.receipt, 'utf8').match(/@\w+/g).sort();
			assert.deepEqual(names, ['@command', '@login', '@service', '@wrapper']);
			const rows = at.rows();
			const files = {
				command: at.command,
				wrapper: at.former,
				service: at.service,
				login: at.login
			};
			for (const [name, file] of Object.entries(files))
				assert.equal(rows[`@${name}`], digestOf(file));
		}
	});
	const former = (name, arrange, listed) =>
		check(name, () => {
			const at = plantInstaller(cases);
			assert.equal(at.run(QUICK).status, 0);
			plant(at.formerUnit, 'former\n');
			arrange(at);
			assert.equal(at.run(QUICK).status, 0);
			assert.equal(at.rows()['@unit'], listed ? digestOf(at.formerUnit) : undefined);
		});
	const row = (at) => fs.appendFileSync(at.receipt, `${digestOf(at.formerUnit)}\t@unit\n`);
	former('a former unit that was ours stays listed', row, true);
	former('a former unit that was never ours is not claimed', () => {}, false);
	former(
		'a former unit the user changed is not claimed',
		(at) => {
			row(at);
			fs.appendFileSync(at.formerUnit, 'mine\n');
		},
		false
	);
}

try {
	pages();
	publications();
	unitEnds();
	owners();
	choices();
	receipts();
} finally {
	finish();
}
