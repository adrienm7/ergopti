// tools/test/shipped_shell/uninstall_moments.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Uninstall At The Wrong Moment
 * DESCRIPTION:
 * uninstall.sh while the disk changes under it, with an environment that holds
 * its own names, or with a tool that ends too early: an answer it could not
 * finish reading never means « there is nothing here », and what it puts back it
 * puts back whole.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { quote } = require('./lib/moved_script.cjs');
const {
	APP,
	desktopExec,
	plantPackage,
	plantStandalone,
	sentence,
	systemdExec
} = require('./lib/uninstall_world.cjs');

linuxOnly('Linux Uninstall At The Wrong Moment');

const cases = openCases('linux uninstall at the wrong moment');
const { check, plant, finish } = cases;
const spelled = (file) =>
	spawnSync('bash', ['-c', 'printf %q "$1"', 'x', file], { encoding: 'utf8' }).stdout;
const invalidSource = (file) => `[uninstall] code=invalid-source path=${spelled(file)}\n`;

/** Settings folders that hold more than their path says. */
function settings() {
	check('the root itself may be the settings folder', () => {
		const at = plantStandalone(cases);
		const run = at.run(['--check'], { XDG_CONFIG_HOME: '/' });
		assert.deepEqual([run.status, run.stderr], [0, '']);
	});
	for (const part of ['..', '.'])
		check(`a missing settings folder spelled with « ${part} » is refused`, () => {
			const at = plantStandalone(cases);
			const folder = `${at.base}/absent/${part}/settings`;
			const run = at.run(['--check'], { XDG_CONFIG_HOME: folder });
			const unit = `${folder}/systemd/user/ergopti-hotstrings.service`;
			assert.deepEqual([run.status, run.stderr], [1, invalidSource(unit)]);
		});
	check('an entry behind a link higher up is not called absent', () => {
		const at = plantStandalone(cases);
		fs.mkdirSync(path.join(at.home, 'elsewhere', 'user'), { recursive: true });
		fs.mkdirSync(at.config);
		fs.symlinkSync(path.join(at.home, 'elsewhere'), path.join(at.config, 'systemd'));
		const run = at.run(['--check']);
		assert.deepEqual([run.status, run.stderr], [1, invalidSource(at.formerUnit)]);
	});
	check('a folder above the account that may not be listed is no obstacle', () => {
		const at = plantStandalone(cases);
		fs.chmodSync(at.base, 0o311);
		try {
			const run = at.run(['--check']);
			assert.deepEqual([run.status, run.stderr], [0, '']);
		} finally {
			fs.chmodSync(at.base, 0o755);
		}
	});
	check('a listing that ends in the middle of a name proves nothing', () => {
		const at = plantStandalone(cases);
		at.stub('find', 'case "$*" in *-maxdepth*) printf half; exit 0 ;; esac; exec find "$@"');
		const run = at.run(['--check']);
		assert.deepEqual([run.status, run.stderr], [1, invalidSource(at.formerUnit)]);
	});
}

/** An entry that comes while its folder is listed. */
function arrivals() {
	/** The first listing of the settings finds what the script plants just before it. */
	const arriving = (name, script, expected) =>
		check(name, () => {
			const at = plantStandalone(cases);
			fs.mkdirSync(at.config);
			plant(path.join(at.base, 'unit'), systemdExec(at.wrapper));
			at.stub('find');
			at.hook(
				'find',
				`[ "\${*: -1}" != -print0 ] || [ -e '${at.base}/once' ] || { : > '${at.base}/once'; ${script(at)}; }`
			);
			const run = at.run(['--check']);
			assert.deepEqual([run.status, run.stderr], [1, expected(at)]);
		});
	const folder = (at) => quote(path.dirname(at.formerUnit));
	const above = (at) => quote(path.join(at.config, 'systemd'));
	arriving(
		'a service that comes at that moment is seen',
		(at) => `mkdir -p ${folder(at)}; cp '${at.base}/unit' ${quote(at.formerUnit)}`,
		() => sentence('service_refused')
	);
	arriving(
		'a link that comes in the place of its folder is not followed',
		(at) => `ln -s / ${above(at)}`,
		(at) => invalidSource(at.formerUnit)
	);
	arriving(
		'a file that comes in the place of its folder is refused',
		(at) => `: > ${above(at)}`,
		(at) => invalidSource(at.formerUnit)
	);
	check('a service that comes in a folder already there is seen', () => {
		const at = plantStandalone(cases);
		fs.mkdirSync(path.dirname(at.formerUnit), { recursive: true });
		plant(path.join(at.base, 'unit'), systemdExec(at.wrapper));
		at.stub('find');
		at.hook('find', `[ "\${*: -1}" != -print0 ] || cp '${at.base}/unit' ${quote(at.formerUnit)}`);
		const run = at.run(['--check']);
		assert.deepEqual([run.status, run.stderr], [1, sentence('service_refused')]);
	});
}

/** Names of the script that the environment holds too. */
function environments() {
	check('what the environment names is neither removed nor erased', () => {
		const at = plantStandalone(cases);
		const data = path.join(at.home, 'data', APP);
		const mine = path.join(at.home, 'mine', APP);
		for (const folder of [data, mine]) plant(path.join(folder, 'keep'));
		const names = ['OWNED', 'OWNED_DIGESTS', 'RECEIPT_FILES', 'RECEIPT_DIGESTS', 'ERASE_FOLDERS'];
		const env = Object.fromEntries(names.map((name) => [name, mine]));
		const run = at.run(['--yes', '--erase-data', data, '--erase-names', APP], env);
		assert.deepEqual([run.status, run.stderr], [0, '']);
		assert.ok(!fs.existsSync(at.lua) && !fs.existsSync(data));
		assert.ok(fs.existsSync(path.join(mine, 'keep')));
	});
}

/** Receipts of other times. */
function receipts() {
	check('a receipt whose files are all gone removes itself alone', () => {
		const at = plantStandalone(cases);
		at.owned.clear();
		at.record(`${'a'.repeat(64)}\tlinux/gone.lua\n`);
		const before = at.files();
		const run = at.run();
		assert.deepEqual([run.status, run.stderr], [0, '']);
		delete before[path.relative(at.home, at.receipt)];
		assert.deepEqual(at.files(), before);
	});
	check('an installation under the former command is removed whole', () => {
		const at = plantStandalone(cases, { command: 'ergopti-hotstrings' });
		at.own('@unit', at.formerUnit, systemdExec(at.wrapper));
		at.own('@autostart', at.formerLogin, desktopExec(at.wrapper));
		assert.equal(at.run().status, 0);
		for (const file of [at.wrapper, at.formerUnit, at.formerLogin, at.lua])
			assert.ok(!fs.existsSync(file), file);
	});
	check('a file in the place of the derived tree is left', () => {
		const at = plantStandalone(cases);
		plant(path.join(at.library, '.bytecode'), 'mine\n');
		assert.equal(at.run().status, 0);
		assert.equal(fs.readFileSync(path.join(at.library, '.bytecode'), 'utf8'), 'mine\n');
	});
	for (const call of [1, 2])
		check(`a login entry of a package that cannot be read (${call}) has one status`, () => {
			const at = plantPackage(cases);
			at.stub('dpkg-query', `echo ${quote(`${APP}: ${at.script}`)}`);
			at.stub('pkexec', 'exit 0');
			at.stub('apt-get', 'exit 0');
			at.stub('sha256sum');
			at.hook('sha256sum', 'exit 3', call);
			plant(at.entry);
			assert.equal(at.spawn(['--yes']).status, 1);
			assert.ok(fs.existsSync(at.entry));
		});
}

const recovery = (at) =>
	path.join(
		at.library,
		fs.readdirSync(at.library).find((name) => name.startsWith('.ergopti-uninstall.'))
	);
const RETAINED = (at) =>
	`[uninstall] code=recovery-retained role=snapshot path=${spelled(recovery(at))}\n`;
/**
 * A removal whose receipt resists, after a hook changed the files already gone.
 * @param {string} name What the case shows.
 * @param {Function} arrange Prepares the installation; returns the shell of that moment.
 * @param {Function} said What stderr holds, whole.
 * @param {Function} [look] More to look at.
 */
const stopped = (name, arrange, said, look = () => {}) =>
	check(name, () => {
		const at = plantStandalone(cases);
		const deep = path.join(at.driver, 'deep', 'more.lua');
		at.own('linux/deep/more.lua', deep);
		at.own('@login', at.login, desktopExec(at.wrapper));
		at.stub('rm', `[ "\${@: -1}" != ${quote(at.receipt)} ] || exit 6\nexec rm "$@"`);
		const moment = arrange(at, deep);
		if (moment) at.hook('rm', `if [ "\${@: -1}" = ${quote(at.receipt)} ]; then ${moment}; fi`);
		const run = at.run();
		assert.equal(run.status, 1);
		assert.equal(run.stderr, said(at, deep));
		look(at, deep);
		assert.ok(fs.existsSync(at.login), 'the files after it are back');
		assert.ok(fs.existsSync(at.lua) || fs.lstatSync(at.lua).isSymbolicLink());
	});

/** Files put back after a removal that stopped. */
function restorations() {
	const FAILED = (file) => `[uninstall] code=rollback-failed role=original path=${spelled(file)}\n`;
	const one = (at, deep) => FAILED(deep) + RETAINED(at);
	stopped(
		'a dangling link that came is said once',
		(_at, deep) => `ln -s nowhere ${quote(deep)}`,
		one
	);
	stopped('a folder that came is said once', (_at, deep) => `mkdir ${quote(deep)}`, one);
	stopped(
		'a link that came is no file, even to the same content with the same rights',
		(at, deep) => {
			fs.chmodSync(deep, 0o777);
			return `cp ${quote(`${at.library}`)}/.ergopti-uninstall.*/3 ${quote(at.home)}/same; ln -s ${quote(at.home)}/same ${quote(deep)}`;
		},
		one,
		(_at, deep) => assert.ok(fs.lstatSync(deep).isSymbolicLink())
	);
	stopped(
		'the same file behind a linked folder is not the one that was removed',
		(at, deep) => {
			const folder = quote(path.dirname(deep));
			return `mkdir ${quote(at.home)}/other; echo more.lua > ${quote(at.home)}/other/more.lua; chmod 644 ${quote(at.home)}/other/more.lua; rmdir ${folder}; ln -s ${quote(at.home)}/other ${folder}`;
		},
		one
	);
	stopped(
		'a folder that is gone keeps no other file from coming back',
		(_at, deep) => `rmdir ${quote(path.dirname(deep))}`,
		one
	);
	stopped(
		'a file that cannot be written again is said',
		(at) => {
			at.stub('cp', 'case "$4" in */deep/.ergopti-restore.*) exit 1 ;; esac; exec cp "$@"');
		},
		one,
		(_at, deep) => assert.deepEqual(fs.readdirSync(path.dirname(deep)), [])
	);
	stopped(
		'a half file that cannot be removed is named',
		(at) => {
			at.stub(
				'rm',
				`[ "\${@: -1}" != ${quote(at.receipt)} ] || exit 6\ncase "$3" in */deep/.ergopti-restore.*) exit 1 ;; esac\nexec rm "$@"`
			);
		},
		(at, deep) => {
			const half = fs.readdirSync(path.dirname(deep)).find((name) => name.startsWith('.ergopti'));
			const file = path.join(path.dirname(deep), half);
			return `[uninstall] code=cleanup-failed role=temporary path=${spelled(file)}\n${RETAINED(at)}`;
		},
		(_at, deep) => assert.ok(fs.existsSync(deep))
	);
	check('copies that cannot be removed at the end are named once', () => {
		const at = plantStandalone(cases);
		at.stub('rm', 'case "$3" in */.ergopti-uninstall.*) exit 1 ;; esac; exec rm "$@"');
		const run = at.run();
		assert.equal(run.status, 1);
		assert.equal(
			run.stderr,
			`[uninstall] code=cleanup-failed role=snapshot path=${spelled(recovery(at))}\n`
		);
		assert.ok(!fs.existsSync(at.lua), 'the removal itself is done');
	});
}

/** Each folder to erase is judged for itself. */
function erasures() {
	const after = (name, make) =>
		check(name, () => {
			const at = plantStandalone(cases);
			const other = path.join(at.home, 'data', APP);
			plant(path.join(other, 'metrics.db'));
			const { folder, names = APP, env, status = 1 } = make(at);
			const args = [
				...['--erase-data', folder],
				...['--erase-data', other],
				...['--erase-names', `${APP}:${names}`]
			];
			const run = at.run(['--yes', ...args], env);
			assert.equal(run.status, status, run.stderr);
			assert.ok(!fs.existsSync(other), 'the folder after it goes');
		});
	after('a folder that is the account does not keep the next one', (at) => {
		const home = path.join(at.base, 'house', APP);
		fs.mkdirSync(home, { recursive: true });
		return { folder: home, env: { HOME: home, XDG_CONFIG_HOME: at.config } };
	});
	after('a folder that holds the script does not keep the next one', (at) => ({
		folder: at.prefix,
		names: path.basename(at.prefix)
	}));
	after('a folder already gone does not keep the next one', (at) => ({
		folder: path.join(at.home, 'absent', APP),
		status: 0
	}));
	check('a link that takes the place of an erased folder is named', () => {
		const at = plantStandalone(cases);
		const data = path.join(at.home, 'data', APP);
		plant(path.join(data, 'metrics.db'));
		at.stub(
			'rm',
			`[ "$1 $3" != "-rf ${data}" ] || { rm "$@"; ln -s nowhere '${data}'; exit 0; }; exec rm "$@"`
		);
		const run = at.run(['--yes', '--erase-data', data, '--erase-names', APP]);
		assert.deepEqual(
			[run.status, run.stderr],
			[1, `[uninstall] code=erase-incomplete path=${spelled(data)}\n`]
		);
	});
}

try {
	settings();
	arrivals();
	environments();
	receipts();
	restorations();
	erasures();
} finally {
	finish();
}
