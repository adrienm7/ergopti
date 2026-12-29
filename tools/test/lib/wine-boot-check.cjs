// tools/test/lib/wine-boot-check.cjs

/**
 * ==============================================================================
 * MODULE: Check Of The Verdict On A Boot Under Wine
 * DESCRIPTION:
 * Pins how the Wine suite reads the start of the driver.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { bootProblem, foreignErrors } = require('./wine-boot.cjs');

/** Only what Wine lacks is forgiven, and each bad end is named. */
function checkBoot() {
	const ended = { status: 0, stopped: null, output: '' };
	const logged = (text) => `2026-12-24 14:38:42:922 [ERROR] ${text}`;
	const wineOnly = logged(
		'[TrayMenuStyle] uxtheme exports no ordinal 135 or 136; the menus stay light.'
	);
	assert.equal(bootProblem(ended, true, `${wineOnly}\n[INFO] [Boot] ready`), null);
	assert.deepEqual(foreignErrors([wineOnly, logged('[TrayMenuStyle] other')].join('\n')), [
		logged('[TrayMenuStyle] other')
	]);
	assert.match(
		bootProblem(ended, true, logged('[Menu] broken')),
		/1 error\(s\):\n.*\[Menu\] broken/
	);
	assert.match(bootProblem(ended, false, 'last line'), /without its ready receipt:\nlast line/);
	const crashed = { ...ended, status: 3, output: 'This global variable has not been assigned' };
	assert.match(bootProblem(crashed, false, ''), /exited 3\.\nThis global variable/);
	assert.match(
		bootProblem({ ...ended, stopped: 'stall' }, false, 'last line'),
		/window:\nlast line/
	);
}

module.exports = { checkBoot };
