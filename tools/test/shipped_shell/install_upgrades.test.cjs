// tools/test/shipped_shell/install_upgrades.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Install Upgrades
 * DESCRIPTION:
 * What install.sh does with an earlier installation: the files it no longer ships
 * go, those the user added stay, and a receipt it cannot trust stops it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { QUICK, digestOf, plantInstaller, plantInstalled } = require('./lib/install_world.cjs');
const { record } = require('./lib/install_refusal.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');

linuxOnly('Linux Install Upgrades');

const cases = openCases('linux install upgrades');
const { check, plant, finish } = cases;

const plantEarlier = (options) => plantInstalled(cases, options);

const file = '_shared/core/i18n/data/locales/en.json';

const RETIRED = ['linux/retired.lua', '_shared/deep/retired.txt'];
/** An installation whose source then loses two files. */
function plantUpgrade() {
	const at = plantInstaller(cases);
	plant(path.join(at.driver, 'retired.lua'));
	plant(path.join(at.common, 'deep', 'retired.txt'));
	assert.equal(at.run(QUICK).status, 0);
	fs.rmSync(path.join(at.driver, 'retired.lua'));
	fs.rmSync(path.join(at.common, 'deep'), { recursive: true });
	return at;
}
const retired = (at, index) => path.join(at.library, RETIRED[index]);

/** An installation over an earlier one. */
function upgrades() {
	check('what the new version no longer ships goes, what the user added stays', () => {
		const at = plantUpgrade();
		plant(path.join(at.library, 'linux', 'mine.lua'));
		plant(path.join(at.library, '.bytecode', 'old.luac'));
		plant(path.join(at.driver, 'deep', 'module.lua'), 'new\n');
		fs.appendFileSync(at.receipt, `${'0'.repeat(64)}\t@login\n${'0'.repeat(64)}\tlinux/gone.lua`);
		assert.equal(at.run(QUICK).status, 0);
		for (const index of [0, 1]) assert.ok(!fs.existsSync(retired(at, index)));
		assert.ok(fs.existsSync(path.join(at.library, 'linux', 'mine.lua')));
		assert.ok(!fs.existsSync(path.join(at.library, '.bytecode')), 'the old compiled driver goes');
		const module = path.join(at.library, 'linux', 'deep', 'module.lua');
		assert.equal(fs.readFileSync(module, 'utf8'), 'new\n');
		assert.equal(at.rows()['linux/deep/module.lua'], digestOf(module));
	});
	const survives = (name, arrange) =>
		check(name, () => {
			const at = plantUpgrade();
			const file = retired(at, 0);
			arrange(file, at);
			const before = at.files()[path.relative(at.home, file)];
			assert.equal(at.run(QUICK).status, 0);
			assert.equal(at.files()[path.relative(at.home, file)], before);
			assert.ok(!fs.existsSync(retired(at, 1)), 'the other one goes');
		});
	survives('a retired file the user changed stays', (file) => fs.appendFileSync(file, 'mine\n'));
	survives('a retired file replaced by a link stays', (file) => {
		fs.renameSync(file, `${file}.real`);
		fs.symlinkSync(`${file}.real`, file);
	});
	check('a retired file behind a linked folder is not ours to remove', () => {
		const at = plantUpgrade();
		const folder = path.join(at.library, '_shared', 'deep');
		const other = path.join(at.home, 'other');
		fs.renameSync(folder, other);
		fs.symlinkSync(other, folder);
		assert.equal(at.run(QUICK).status, 0);
		assert.ok(fs.existsSync(path.join(other, 'retired.txt')));
	});
	for (const [name, script] of [
		['that cannot be read', 'exit 1'],
		['that cannot be removed', '']
	])
		check(`a retired file ${name} stops the installation`, () => {
			const at = plantUpgrade();
			if (script) fs.chmodSync(retired(at, 0), 0);
			else at.stub('rm', 'case "${@: -1}" in *retired*) exit 1 ;; esac; exec rm "$@"');
			assert.equal(at.run(QUICK).status, 1);
			assert.ok(!fs.existsSync(path.join(at.base, 'log', 'luajit.count.2')));
			assert.equal(at.calls('luajit').length, 1, 'the new driver is not compiled');
		});
	for (const [name, row, code, file] of [
		['no digest', `x\tlinux/x`, 'prior-receipt-invalid'],
		['a digest too short', `${'0'.repeat(63)}\tlinux/x`, 'prior-receipt-invalid'],
		['no path', '0'.repeat(64), 'prior-receipt-invalid'],
		['a path outside', `${'0'.repeat(64)}\tlinux/../../x`, 'prior-receipt-unsafe', 'linux/../../x'],
		['a path twice spelled', `${'0'.repeat(64)}\tlinux//x`, 'prior-receipt-unsafe', 'linux//x'],
		['a path with a dot', `${'0'.repeat(64)}\tlinux/./x`, 'prior-receipt-unsafe', 'linux/./x'],
		[
			'a path with a backslash',
			`${'0'.repeat(64)}\tlinux/a\\b`,
			'prior-receipt-unsafe',
			'linux/a\\b'
		]
	])
		check(`an earlier receipt with ${name} is refused`, () => {
			const at = plantUpgrade();
			fs.writeFileSync(at.receipt, `${row}\n`);
			const run = at.run(QUICK);
			assert.deepEqual([run.status, run.stderr], [1, record(code, file ?? at.receipt)]);
			assert.ok(fs.existsSync(retired(at, 0)));
		});
}

function upgradeFailures() {
	const derived = (at) => record('invalid-derived-tree', path.join(at.library, '.bytecode'));
	for (const [name, arrange] of [
		['a file', (tree) => plant(tree)],
		['a link', (tree) => fs.symlinkSync('linux', tree)],
		['a dangling link', (tree) => fs.symlinkSync('nowhere', tree)]
	])
		check(`${name} in the place of the compiled driver is refused before the copy`, () => {
			const at = plantUpgrade();
			arrange(path.join(at.library, '.bytecode'));
			const before = at.files();
			const run = at.run(QUICK);
			assert.deepEqual([run.status, run.stderr], [1, derived(at)]);
			assert.deepEqual(at.files(), before);
		});
	for (const [name, arrange] of [
		['is read', (at) => at.stub('tar', 'case "$*" in *-cf*) exit 2 ;; esac; exec tar "$@"')],
		[
			'is written',
			(at) => at.stub('tar', 'case "$*" in *-xf*) cat > /dev/null; exit 2 ;; esac; exec tar "$@"')
		],
		['of the common part is written', (at) => at.stub('cp', 'exit 2')],
		['is listed', (at) => plant(path.join(at.driver, 'install', 'ownership.sh'), 'exit 2\n')]
	])
		check(`a copy that fails while it ${name} stops the installation`, () => {
			const at = plantInstaller(cases);
			arrange(at);
			assert.equal(at.run(QUICK).status, 2);
			assert.ok(!fs.existsSync(at.command), 'no command starts it');
			assert.deepEqual(at.calls('setup_permissions'), []);
		});
	check('the rows of the startup entries survive an installation without a service', () => {
		const at = plantEarlier();
		const DIGEST = 'a'.repeat(64);
		const rows = ['@unit', '@service', '@login'];
		fs.appendFileSync(
			at.receipt,
			rows
				.map((name) => `${DIGEST}\t${name}\n`)
				.join('')
				.trimEnd()
		);
		assert.equal(at.run(QUICK).status, 0);
		for (const name of rows) assert.equal(at.rows()[name], DIGEST);
		assert.equal(fs.readFileSync(at.receipt, 'utf8').split('@login').length, 2, 'once each');
	});
	for (const [name, rows] of [
		['a wrong digest', ['x\t@unit']],
		['two rows', [`${'a'.repeat(64)}\t@login`, `${'a'.repeat(64)}\t@login`]]
	])
		check(`${name} for a startup entry is refused before the copy`, () => {
			const at = plantEarlier();
			fs.appendFileSync(at.receipt, `${rows.join('\n')}\n`);
			const before = at.files();
			assert.equal(at.run(QUICK).status, 1);
			assert.deepEqual(at.files(), before);
		});
}

try {
	upgrades();
	upgradeFailures();
} finally {
	finish();
}
