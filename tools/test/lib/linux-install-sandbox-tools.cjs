// tools/test/lib/linux-install-sandbox-tools.cjs

/**
 * ==============================================================================
 * MODULE: Linux Install Sandbox Tools
 * DESCRIPTION:
 * The two small helpers the install.sh sandbox and its cases share: a path as
 * the Bash of this host reads it, and an executable that stands for a program.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

/**
 * A path as Bash reads it: Git for Windows names its drives /c, /d...
 * @param {string} value A native path.
 * @returns {string}
 */
function bashPath(value) {
	if (process.platform !== 'win32') return value;
	return value
		.replaceAll('\\', '/')
		.replace(/^([A-Za-z]):/, (_, drive) => `/${drive.toLowerCase()}`);
}

/** Writes an executable stub. */
function stub(dir, name, body) {
	const file = path.join(dir, name);
	fs.writeFileSync(file, `#!/usr/bin/env bash\n${body}\n`, 'utf8');
	fs.chmodSync(file, 0o755);
}

module.exports = { bashPath, stub };
