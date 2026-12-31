// tools/test/shipped_shell/uninstall_edges.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Uninstall Edges
 * DESCRIPTION:
 * uninstall.sh where one answer looks like another: a copy put back damaged, an
 * entry that arrives or cannot be listed, a session read badly once, a receipt
 * that is a folder. Each is told for what it is, and nothing stays behind.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { quote, spelled } = require('./lib/moved_script.cjs');
const { filesBelow } = require('./lib/planted_files.cjs');
const { APP, plantPackage, plantStandalone, sentence } = require('./lib/uninstall_world.cjs');

linuxOnly('Linux Uninstall Edges');

const cases = openCases('linux uninstall edges');
const { check, plant, finish } = cases;
const invalidSource = (file) => `[uninstall] code=invalid-source path=${spelled(file)}\n`;

/** What a check says of a settings folder whose names may not be listed. */
const unlisted = (name, make, said) =>
	check(name, () => {
		const at = plantStandalone(cases);
		const folder = make(at);
		fs.chmodSync(folder, 0o311);
		try {
			const run = at.run(['--check']);
			assert.deepEqual([run.status, run.stderr], [1, said(at)]);
		} finally {
			fs.chmodSync(folder, 0o755);
		}
	});

try {
	check('a removal leaves no folder of the application', () => {
		const at = plantStandalone(cases);
		const known = [...at.owned.values(), at.receipt];
		for (const name of Object.keys(filesBelow(at.library))) {
			const file = path.join(at.library, name);
			if (!known.includes(file)) at.own(name, file, fs.readFileSync(file, 'utf8'));
		}
		const run = at.run();
		assert.deepEqual([run.status, run.stderr], [0, '']);
		assert.ok(!fs.existsSync(at.library));
	});
	check('a copy that comes back damaged is not put in place, and the good one is kept', () => {
		const at = plantStandalone(cases);
		at.stub('rm', `[ "\${@: -1}" != ${quote(at.receipt)} ] || exit 6\nexec rm "$@"`);
		at.stub(
			'cp',
			'cp "$@" || exit; case "$4" in */.ergopti-restore.*) echo damaged >> "$4" ;; esac'
		);
		const run = at.run();
		assert.equal(run.status, 1);
		assert.ok(!fs.existsSync(at.lua));
		assert.ok(
			run.stderr.includes(`code=rollback-failed role=original path=${spelled(at.lua)}\n`),
			run.stderr
		);
		assert.ok(run.stderr.includes('code=recovery-retained role=snapshot'), run.stderr);
	});
	check('a session read badly once is still waited for', () => {
		const at = plantStandalone(cases);
		const start = fs
			.readFileSync(`/proc/${process.pid}/stat`, 'utf8')
			.split(') ')
			.at(-1)
			.split(' ')[19];
		at.stub('sleep', 'exit 0');
		at.stub('cat');
		at.hook('cat', 'exit 1', 1);
		const run = at.run(['--check', '--wait-owner', `${process.pid}:${start}`]);
		assert.deepEqual([run.status, run.stderr], [1, sentence('shutdown_timeout')]);
	});
	check('a login entry nobody could compare is told, once the package is gone', () => {
		const at = plantPackage(cases);
		at.stub('dpkg-query', `echo ${quote(`${APP}: ${at.script}`)}`);
		for (const program of ['pkexec', 'apt-get']) at.stub(program, 'exit 0');
		plant(at.entry);
		// The line it is compared with cannot be written.
		const run = at.spawn(['--yes'], {
			'BASH_FUNC_printf%%':
				'() { [ "${FUNCNAME[1]:-}" != ergopti_desktop_exec ] || return 1; builtin printf "$@"; }'
		});
		assert.equal(run.status, 1);
		assert.ok(fs.existsSync(at.entry));
	});
	check('a receipt that is a folder is no receipt', () => {
		const at = plantStandalone(cases);
		fs.rmSync(at.receipt);
		plant(path.join(at.receipt, 'deep'));
		const run = at.run();
		assert.deepEqual([run.status, run.stderr], [1, sentence('manifest_missing')]);
	});
	check('the folder to erase may be named last', () => {
		const at = plantStandalone(cases);
		const data = path.join(at.home, 'data', APP);
		plant(path.join(data, 'metrics.db'));
		const run = at.run(['--yes', '--erase-names', APP, '--erase-data', data]);
		assert.deepEqual([run.status, run.stderr], [0, '']);
		assert.ok(!fs.existsSync(data));
	});
	check('a missing apt is named to a script that asked for no dialog', () => {
		const at = plantPackage(cases);
		at.stub('dpkg-query', `echo ${quote(`${APP}: ${at.script}`)}`);
		const run = at.spawn(['--yes']);
		assert.deepEqual([run.status, run.stderr], [69, 'missing-program apt-get\n']);
	});
	check('a foreign service that comes while its folders are listed is called foreign', () => {
		const at = plantStandalone(cases);
		fs.mkdirSync(at.config);
		plant(path.join(at.base, 'entry'), 'Exec=/another\n');
		at.stub('find');
		at.hook(
			'find',
			`[ "\${*: -1}" != -print0 ] || { mkdir -p ${quote(path.dirname(at.formerUnit))}; cp '${at.base}/entry' ${quote(at.formerUnit)}; }`
		);
		const run = at.run(['--check']);
		const [first] = run.stderr.split('\n');
		assert.equal(run.status, 1);
		assert.equal(`${first}\n`, sentence('foreign_startup_entry', at.formerUnit));
	});
	check('a program in the place of a folder is refused without a word of the shell', () => {
		const at = plantStandalone(cases);
		plant(path.dirname(at.formerLogin), '#!/bin/sh\n', 0o755);
		const run = at.run(['--check']);
		assert.deepEqual([run.status, run.stderr], [1, invalidSource(at.formerLogin)]);
	});
	check('a removal nobody confirmed removes nothing, whatever rm would answer', () => {
		const at = plantStandalone(cases);
		at.stub('rm', 'exit 1');
		const run = at.run([]);
		assert.deepEqual([run.status, at.calls('rm')], [64, []]);
		assert.equal(run.stderr, sentence('confirmation_required'));
	});
	check('a folder that resists is named under the strict rules of POSIX too', () => {
		const at = plantStandalone(cases);
		const data = path.join(at.home, 'data', APP);
		plant(path.join(data, 'metrics.db'));
		at.stub('rm', `[ "\${@: -1}" != ${quote(data)} ] || exit 1; exec rm "$@"`);
		const run = at.run(['--yes', '--erase-names', APP, '--erase-data', data], {
			POSIXLY_CORRECT: '1'
		});
		assert.deepEqual(
			[run.status, run.stderr],
			[1, `[uninstall] code=erase-incomplete path=${spelled(data)}\n`]
		);
	});
	check('each folder is listed once', () => {
		const at = plantStandalone(cases);
		fs.mkdirSync(at.config);
		at.stub('find');
		assert.equal(at.run(['--check']).status, 0);
		const listed = at.calls('find').filter((words) => words.includes('-maxdepth'));
		assert.deepEqual(
			listed.map(([folder]) => folder),
			[at.config]
		);
	});
	unlisted(
		'a dangling link is seen in a folder that may not be listed',
		(at) => {
			const folder = path.dirname(at.formerUnit);
			fs.mkdirSync(folder, { recursive: true });
			fs.symlinkSync('nowhere', at.formerUnit);
			return folder;
		},
		(at) => invalidSource(at.formerUnit)
	);
	unlisted(
		'a dangling folder is seen in one that may not be listed',
		(at) => {
			fs.mkdirSync(at.config);
			fs.symlinkSync('nowhere', path.join(at.config, 'systemd'));
			return at.config;
		},
		(at) => invalidSource(at.formerUnit)
	);
} finally {
	finish();
}
