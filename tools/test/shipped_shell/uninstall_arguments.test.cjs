// tools/test/shipped_shell/uninstall_arguments.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Uninstall Arguments
 * DESCRIPTION:
 * What uninstall.sh accepts on its command line, how long it waits for the
 * session that asked for it, and how the menu's user learns of a failure.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawn, spawnSync } = require('node:child_process');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { plantStandalone, sentence } = require('./lib/uninstall_world.cjs');

linuxOnly('Linux Uninstall Arguments');

const cases = openCases('linux uninstall arguments');
const { check, plant, finish } = cases;
const GUI = ['--gui', 'The title', 'The body', 'Install {1}'];

/** Command lines that remove nothing. */
function calls() {
	const at = plantStandalone(cases);
	const before = at.files();
	const usage = (args, said = '') =>
		check(`« ${args.join(' ')} » is refused`, () => {
			const run = at.spawn(args);
			assert.deepEqual([run.status, run.stdout, run.stderr], [64, '', said]);
			assert.deepEqual(at.files(), before);
		});
	usage(['--wait-owner']);
	for (const owner of ['', '12', '12:', 'x12:3', '12:3x']) usage(['--wait-owner', owner, '--yes']);
	usage(['--gui', 'title', 'body']);
	for (const word of ['', '--yes', '--check', '--wait-owner', '--gui', '--prefix'])
		usage(['--gui', word, 'body', 'missing', '--check']);
	usage(['--gui', 'title', '--yes', 'missing', '--check']);
	usage(['--gui', 'title', 'body', '--yes', '--check']);
	usage(['--erase-data']);
	usage(['--erase-data', 'relative', '--erase-names', 'x', '--check']);
	usage(['--erase-data', '/x', '--check']);
	usage(['--erase-names']);
	usage(['--erase-names', '', '--check']);
	usage(['--erase-secrets', 'only']);
	usage(['--erase-secrets', '', 'value', '--check']);
	usage(['--erase-secrets', 'attribute', '', '--check']);
	usage(['--erase-incomplete']);
	usage(['--prefix'], sentence('missing_prefix_value'));
	usage(['--prefix', '', '--check'], sentence('missing_prefix_value'));
	usage(['--prefix', '--check'], sentence('missing_prefix_value'));
	usage(['--remove'], sentence('unsupported_argument', '--remove'));
	usage([], sentence('confirmation_required'));
	usage(['--prefix', at.prefix], sentence('confirmation_required'));
	check('a check needs no confirmation and changes nothing', () => {
		const run = at.run(['--check']);
		assert.deepEqual([run.status, run.stdout, run.stderr], [0, '', '']);
		assert.deepEqual(at.files(), before);
		assert.deepEqual(fs.readdirSync(at.env.XDG_RUNTIME_DIR), []);
	});
	check('a relative prefix that begins with a dash is named with ./', () => {
		fs.symlinkSync(at.prefix, path.join(at.base, '-odd'));
		assert.equal(at.spawn(['--prefix', './-odd', '--check']).status, 0);
	});
	check('without a prefix the one of the account is meant', () => {
		const other = plantStandalone(cases);
		assert.equal(other.spawn(['--check']).stderr, sentence('prefix_missing'));
		fs.symlinkSync(other.prefix, path.join(other.home, '.local'));
		assert.equal(other.spawn(['--check']).status, 0);
		const homeless = other.spawn(['--check'], { HOME: undefined, XDG_CONFIG_HOME: other.config });
		assert.deepEqual([homeless.status, homeless.stderr], [1, sentence('prefix_missing')]);
	});
}

/** The start time /proc gives a process. */
const startOf = (pid) =>
	fs.readFileSync(`/proc/${pid}/stat`, 'utf8').split(') ').at(-1).split(' ')[19];

/** The removal waits for the very session that asked for it, and no other. */
function owners() {
	const waiting = (name, pid, start, arrange, expected) =>
		check(name, () => {
			const at = plantStandalone(cases);
			at.stub('sleep', 'exit 0');
			at.stub('cat');
			arrange(at);
			const run = at.run(['--check', '--wait-owner', `${pid}:${start}`]);
			assert.deepEqual([run.status, at.calls('sleep').length], expected, run.stderr);
			if (expected[0] !== 0) assert.equal(run.stderr, sentence('shutdown_timeout'));
		});
	const here = process.pid;
	const start = startOf(here);
	waiting('a session that is gone is not waited for', 4194305, '1', () => {}, [0, 0]);
	waiting('a number another process took is not waited for', here, `${start}0`, () => {}, [0, 0]);
	waiting('a session that never ends stops the removal', here, start, () => {}, [1, 300]);
	waiting(
		'a session whose state cannot be read once is looked at again',
		here,
		start,
		(at) => {
			at.hook('cat', 'exit 1', 1);
			at.hook('cat', 'echo "1 (x) S 1"; exit 0', 2);
		},
		[0, 1]
	);
	waiting(
		'the wait ends with the session',
		here,
		start,
		(at) => at.hook('cat', 'echo "1 (a) b) S 1"; exit 0', 3),
		[0, 2]
	);
	check('a session that ended but was not collected is not waited for', () => {
		// A shell would collect the ended child by itself, now and then.
		const uncollected =
			'import os, time\npid = os.fork()\nif not pid: os._exit(0)\nprint(pid, flush=True)\ntime.sleep(60)';
		const parent = spawn('python3', ['-I', '-c', uncollected], {
			stdio: ['ignore', 'pipe', 'ignore']
		});
		try {
			const buffer = Buffer.alloc(16);
			const { fd } = parent.stdout._handle;
			let read = 0;
			while (read === 0)
				try {
					read = fs.readSync(fd, buffer);
				} catch (error) {
					if (error.code !== 'EAGAIN') throw error;
				}
			const pid = buffer.toString('utf8', 0, read).trim();
			while (!/\) Z /.test(fs.readFileSync(`/proc/${pid}/stat`, 'utf8')))
				spawnSync('sleep', ['0.01']);
			const at = plantStandalone(cases);
			at.stub('sleep', 'exit 0');
			const run = at.run(['--check', '--wait-owner', `${pid}:${startOf(pid)}`]);
			assert.deepEqual([run.status, at.calls('sleep')], [0, []]);
		} finally {
			parent.kill('SIGKILL');
		}
	});
}

/** How a failure reaches someone who asked from the menu. */
function dialogs() {
	const failing = (name, arrange, expected) =>
		check(name, () => {
			const at = plantStandalone(cases);
			fs.rmSync(at.receipt);
			plant(path.join(at.driver, 'core', 'ui', 'ui', 'dialog_host.lua'));
			arrange(at);
			const run = at.run(['--yes', ...GUI]);
			assert.equal(run.status, 1);
			expected(at, run.stderr.replace(sentence('manifest_missing'), ''));
		});
	const shown = (at) => [
		path.join(at.driver, 'core', 'ui', 'ui', 'dialog_host.lua'),
		...['--error', '--no-markup', '--title=The title', '--text=The body']
	];
	const FAILED = 'The title: The body\n';
	failing(
		'the dialog of the installation shows it',
		(at) => {
			at.stub('luajit', 'exit 0');
			at.stub('notify-send', 'exit 0');
		},
		(at, said) => {
			assert.deepEqual(at.calls('luajit'), [shown(at)]);
			assert.deepEqual([said, at.calls('notify-send')], ['', []]);
		}
	);
	failing(
		'the private runtime of the installation is preferred',
		(at) => {
			at.stub('luajit', 'exit 0');
			fs.mkdirSync(path.join(at.driver, 'runtime', 'bin'), { recursive: true });
			at.stub('private', 'exit 0');
			fs.symlinkSync(
				path.join(at.tools, 'private'),
				path.join(at.driver, 'runtime', 'bin', 'luajit')
			);
		},
		(at, said) => {
			assert.deepEqual(at.calls('private'), [shown(at)]);
			assert.deepEqual([said, at.calls('luajit')], ['', []]);
		}
	);
	failing(
		'a dialog that fails leaves the terminal and a notification',
		(at) => {
			at.stub('luajit', 'exit 1');
			at.stub('notify-send', 'exit 0');
		},
		(at, said) => {
			assert.equal(said, FAILED);
			assert.deepEqual(at.calls('notify-send'), [
				['--urgency=critical', '--', 'The title', 'The body']
			]);
		}
	);
	failing(
		'without LuaJIT nor notifications the terminal says both',
		() => {},
		(_at, said) => assert.equal(said, FAILED + sentence('no_dialog_tool'))
	);
	failing(
		'a missing dialog is not run',
		(at) => {
			at.stub('luajit', 'exit 0');
			fs.rmSync(path.join(at.driver, 'core', 'ui', 'ui', 'dialog_host.lua'));
		},
		(at, said) => {
			assert.equal(said, FAILED + sentence('no_dialog_tool'));
			assert.deepEqual(at.calls('luajit'), []);
		}
	);
	failing(
		'a notification that fails is told',
		(at) => at.stub('notify-send', 'exit 1'),
		(_at, said) => assert.equal(said, FAILED + sentence('notification_failed'))
	);
}

function silences() {
	check('a success opens no dialog', () => {
		const at = plantStandalone(cases);
		plant(path.join(at.driver, 'core', 'ui', 'ui', 'dialog_host.lua'));
		at.stub('luajit', 'exit 0');
		const run = at.run(['--check', ...GUI]);
		assert.deepEqual([run.status, run.stderr, at.calls('luajit')], [0, '', []]);
	});
	check('a failure in a terminal opens no dialog', () => {
		const at = plantStandalone(cases);
		fs.rmSync(at.receipt);
		at.stub('notify-send', 'exit 0');
		const run = at.run();
		assert.equal(run.stderr, sentence('manifest_missing'));
		assert.deepEqual(at.calls('notify-send'), []);
	});
}

try {
	calls();
	owners();
	dialogs();
	silences();
} finally {
	finish();
}
