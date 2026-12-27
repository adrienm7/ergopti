// tools/test/mutation/tools/maintainer-moves/lib/git-stand-in.js

/**
 * ==============================================================================
 * MODULE: Stand-In Git
 * DESCRIPTION:
 * A shell script put alone on the PATH of a mover, which does what a test asks
 * before it hands over to the real Git.
 * ==============================================================================
 */

import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';

/** Why a test using the stand-in does not run on Windows. */
const shell = { skip: process.platform === 'win32' && 'a shell script stands in for Git' };

/**
 * Puts a `git` of the test alone on the PATH.
 * @param {object} repo A repository of repo.js.
 * @param {string} body What it does before handing over to the real Git.
 * @returns {{PATH: string}} The environment that makes the command use it.
 */
function standIn(repo, body) {
	const real = spawnSync('which', ['git'], { encoding: 'utf8' }).stdout.trim();
	const bin = path.join(repo.base, 'bin');
	fs.mkdirSync(bin);
	fs.writeFileSync(path.join(bin, 'git'), `#!/bin/sh\n${body}\nexec '${real}' "$@"\n`, {
		mode: 0o755
	});
	return { PATH: bin };
}

export { shell, standIn };
