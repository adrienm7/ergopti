// tools/test/lib/left-runners-check.cjs

/**
 * ==============================================================================
 * MODULE: Check Of The Runners A Batch Leaves
 * DESCRIPTION:
 * Runs a batch that leaves its private runner behind, and checks that the Wine suite
 * deletes it with those of dead runs, and no other file.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { putBackEntryBoot, removeLeftRunners } = require('./private-runners.cjs');

/**
 * A stopped batch leaves the private runner of its test in the checkout: it once stayed
 * there until someone deleted it. A stand-in for Wine leaves one, as a killed test does.
 * @param {Function} runFiles The runner of one batch, from run-ahk-wine-suite.cjs.
 * @returns {Promise<void>}
 */
async function checkLeftRunners(runFiles) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-left-runners-'));
	const tests = path.join(folder, 'tests');
	const inTests = () => fs.readdirSync(tests).sort();
	const put = (names) => names.forEach((name) => fs.writeFileSync(path.join(tests, name), ''));
	const { PATH } = process.env;
	try {
		fs.mkdirSync(tests);
		const left = '.ergopti_native_retirement_child_';
		fs.writeFileSync(
			path.join(folder, 'wine'),
			`#!/bin/sh\n: > "${left}\${ERGOPTI_TEST_RUN_OWNER}_1_2_3.ahk"\n` +
				'cd ../_generated && mkdir entry_boot.lock && : > ../.ergopti_entry_probe.tmp\n' +
				'mv personal_shortcuts.ahk personal_shortcuts.ahk.kept\n' +
				'echo "; Private test forwarding include." > personal_shortcuts.ahk\n' +
				'printf %s "$ERGOPTI_TEST_RUN_OWNER" > entry_boot.lock/owner\n',
			{ mode: 0o755 }
		);
		// No process has the id 0; the parent of this one lives.
		const others = [
			`${left}wine${process.ppid}-0_1_2_3.ahk`,
			`.ergopti_start_custody_child_wine${process.pid}-1_1_2_3.ahk`,
			'.ergopti_startup_wine.ahk',
			'run_all.ahk'
		].sort();
		const dead = [`${left}12_34_56.ahk`, `${left}wine0-3_1_2_3.ahk`];
		put([...others, ...dead]);
		assert.deepEqual(removeLeftRunners(tests).sort(), dead.sort());
		assert.deepEqual(inTests(), others, 'a runner in use, or another file, stays');
		put(dead);
		const generated = path.join(folder, '_generated');
		const stub = path.join(generated, 'personal_shortcuts.ahk');
		const lock = path.join(generated, 'entry_boot.lock');
		const probe = path.join(folder, '.ergopti_entry_probe.tmp');
		fs.mkdirSync(lock, { recursive: true });
		fs.writeFileSync(stub, '; Private test forwarding include.\n');
		fs.writeFileSync(probe, '');
		assert.equal(putBackEntryBoot(folder), false, 'a boot that has not said whose it is');
		for (const owner of [`wine${process.ppid}-0`, `wine${process.pid}-0`, '1234']) {
			fs.writeFileSync(path.join(lock, 'owner'), owner);
			assert.equal(putBackEntryBoot(folder, { index: 1 }), false, `a boot in use: ${owner}`);
		}
		assert.ok(fs.existsSync(probe) && fs.existsSync(stub));
		fs.writeFileSync(path.join(lock, 'owner'), 'wine0-3');
		assert.equal(putBackEntryBoot(folder), true);
		assert.deepEqual(fs.readdirSync(generated), [], 'the user had no such file');
		assert.ok(!fs.existsSync(probe));
		fs.writeFileSync(stub, 'mine');
		const desktop = { index: 0, env: { PATH: `${folder}${path.delimiter}${PATH}` } };
		process.env.PATH = desktop.env.PATH;
		const session = { root: folder, ahk: 'AutoHotkey64.exe', stop() {} };
		await runFiles(session, desktop, tests, ['unit/a.ahk'], null, 0);
		assert.deepEqual(inTests(), others, 'neither this batch nor a dead run leaves one');
		assert.equal(
			fs.readFileSync(stub, 'utf8'),
			'mine',
			"a stopped boot gives the user's file back"
		);
		assert.deepEqual(fs.readdirSync(generated), ['personal_shortcuts.ahk']);
		assert.ok(!fs.existsSync(probe), 'nor the script of a boot');
	} finally {
		process.env.PATH = PATH;
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

module.exports = { checkLeftRunners };
