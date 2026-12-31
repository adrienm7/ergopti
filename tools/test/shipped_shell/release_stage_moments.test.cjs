// tools/test/shipped_shell/release_stage_moments.test.cjs

/**
 * ==============================================================================
 * MODULE: Release Stage At The Wrong Moment
 * DESCRIPTION:
 * release_stage.sh when its launcher, its stage or its receipt became something
 * else that looks the same: each is refused for what it is, silently, and no app
 * is named.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { quote } = require('./lib/moved_script.cjs');
const { plantRelease, receipt } = require('./lib/release_stage_world.cjs');

linuxOnly('Release Stage At The Wrong Moment');

const cases = openCases('release stage at the wrong moment');
const { check, finish } = cases;

/** One update that ends by a silent refusal. */
const refused = (name, arrange, downloads) =>
	check(name, () => {
		const at = plantRelease(cases);
		const run = at.run(arrange(at) || {});
		assert.deepEqual([run.status, run.stdout, run.stderr], [10, '', '']);
		assert.equal(at.downloads().length, downloads);
		assert.deepEqual(at.calls('shasum'), []);
	});

refused(
	'a link to the launcher is not the launcher',
	(at) => {
		fs.renameSync(at.launcher, `${at.launcher}.real`);
		fs.symlinkSync(`${at.launcher}.real`, at.launcher);
		const { dev, ino } = fs.lstatSync(at.launcher);
		return { ERGOPTI_LAUNCHER_DEVICE: String(dev), ERGOPTI_LAUNCHER_INODE: String(ino) };
	},
	0
);
refused(
	'a stage that is gone after the download is refused without a word',
	(at) => {
		at.env.DURING = `rm -r ${quote(at.stage)}`;
	},
	2
);
refused(
	'a stage that is a link after the download is refused',
	(at) => {
		at.env.DURING = `mv ${quote(at.stage)} ${quote(at.stage)}.moved; ln -s ${quote(at.stage)}.moved ${quote(at.stage)}`;
	},
	2
);
refused(
	'a link that took the number of the stage is refused',
	(at) => {
		// A disk may give the number of a removed folder to the next file.
		const moved = `${quote(at.stage)}.moved`;
		at.env.DURING = `mv ${quote(at.stage)} ${moved}; ln -s ${moved} ${quote(at.stage)}`;
		at.hook(
			'stat',
			`[ ! -L ${quote(at.stage)} ] || [ "\${*: -1}" != ${quote(at.stage)} ] || { stat -c %d:%i ${moved}; exit 0; }`
		);
	},
	2
);
refused(
	'a linked receipt is refused, even of the right length',
	(at) => {
		const file = quote(`${at.stage}/download-receipt.json`);
		// The length of a link is the length of the name it holds.
		const name = 'r'.repeat(receipt('complete').length);
		at.env.DURING = `mv ${file} ${quote(at.stage)}/${name}; ln -s ${name} ${file}`;
	},
	2
);
refused(
	'a receipt far too long is refused',
	(at) => {
		at.env.RECEIPT = `${'x'.repeat(200)}\\n`;
	},
	2
);

finish();
