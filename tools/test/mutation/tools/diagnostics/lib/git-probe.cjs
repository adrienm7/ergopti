// tools/test/mutation/tools/diagnostics/lib/git-probe.cjs

/**
 * ==============================================================================
 * MODULE: Child Process Git Probe
 * DESCRIPTION: Preloaded with `-r` into a command line under test: no git runs,
 * and each attempt is named on stdout before being refused.
 * ==============================================================================
 */
'use strict';

const childProcess = require('node:child_process');

childProcess.execFileSync = (command, args, options) => {
	process.stdout.write(`PROBE ${command} ${args[0]} in ${options.cwd}\n`);
	throw new Error('refused by probe');
};
