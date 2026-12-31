// tools/test/shipped_shell/uninstall_signals.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Uninstall Interrupted
 * DESCRIPTION:
 * uninstall.sh stopped by a signal while it removes the application. The exit
 * trap saw the status of the last command, 0, so a stopped removal put the
 * application back and then erased the settings and the keys of the user.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { quote } = require('./lib/moved_script.cjs');
const { APP, plantStandalone } = require('./lib/uninstall_world.cjs');

linuxOnly('Linux Uninstall Interrupted');

const cases = openCases('linux uninstall interrupted');
const { check, plant, finish } = cases;
const SIGNALS = [
	['HUP', 129],
	['INT', 130],
	['TERM', 143]
];

/** Asks for a removal with everything of the user, stopped when rm meets a pattern. */
function interrupted(signal, pattern) {
	const at = plantStandalone(cases);
	const data = path.join(at.home, 'data', APP);
	plant(path.join(data, 'settings.toml'));
	at.stub('secret-tool', 'exit 0');
	at.stub(
		'rm',
		`case "\${*: -1}" in ${pattern(at)}) [ -e '${at.base}/once' ] || { : > '${at.base}/once'; kill -${signal} "$PPID"; } ;; esac; exec rm "$@"`
	);
	const run = at.run([
		...['--yes', '--erase-data', data, '--erase-names', APP],
		...['--erase-secrets', 'service', 'keys']
	]);
	return { at, run, data };
}

try {
	for (const [signal, status] of SIGNALS) {
		check(`a removal stopped by ${signal} puts the application back and erases nothing`, () => {
			const { at, run, data } = interrupted(signal, (world) => quote(world.lua));
			assert.ok(fs.existsSync(at.lua), 'the application is back');
			assert.ok(fs.existsSync(data), 'the settings are there');
			assert.deepEqual(at.calls('secret-tool'), [], 'the keys are there');
			assert.equal(run.status, status, run.stderr);
		});
		check(`a stop by ${signal} once the application is gone erases nothing more`, () => {
			const { at, run, data } = interrupted(signal, () => '*/.ergopti-uninstall.*');
			assert.ok(!fs.existsSync(at.lua), 'the removal was done');
			assert.ok(fs.existsSync(data), 'the settings are there');
			assert.deepEqual(at.calls('secret-tool'), [], 'the keys are there');
			assert.equal(run.status, status, run.stderr);
		});
	}
} finally {
	finish();
}
