// tools/test/mutation/tools/build/lib/tmp-tree.cjs

/**
 * ==============================================================================
 * MODULE: Temporary File Tree
 * DESCRIPTION:
 * A tree of real files for the tools that read the disk, in a temporary folder
 * resolved through its links and removed when the test ends.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

/**
 * Writes a temporary tree.
 * @param {object} t The test's context.
 * @param {string} prefix The temporary folder's name prefix.
 * @param {Record<string, string>} [files] Path below the folder -> content.
 * @returns {string} Absolute folder.
 */
function tmpTree(t, prefix, files = {}) {
	const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), prefix)));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	for (const [name, content] of Object.entries(files)) {
		fs.mkdirSync(path.dirname(path.join(root, name)), { recursive: true });
		fs.writeFileSync(path.join(root, name), content);
	}
	return root;
}

module.exports = { tmpTree };
