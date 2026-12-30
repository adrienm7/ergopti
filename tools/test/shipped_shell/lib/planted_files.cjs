// tools/test/shipped_shell/lib/planted_files.cjs

/**
 * ==============================================================================
 * MODULE: Planted Files
 * DESCRIPTION:
 * Lists what a folder holds without ever following a link: a case may plant one
 * to a system folder, which Node's own recursive listing would walk through.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

/**
 * Every file, link and special file below a folder, with its rights and content.
 * @param {string} root The folder.
 * @returns {Record<string, string>} What each holds, by path below the folder.
 */
function filesBelow(root) {
	const found = {};
	const walk = (folder) => {
		for (const entry of fs.readdirSync(folder, { withFileTypes: true })) {
			const file = path.join(folder, entry.name);
			const name = path.relative(root, file);
			if (entry.isDirectory()) walk(file);
			else if (entry.isSymbolicLink()) found[name] = `link ${fs.readlinkSync(file)}`;
			else if (entry.isFile())
				found[name] = `${(fs.statSync(file).mode & 0o777).toString(8)} ${fs.readFileSync(file)}`;
			else found[name] = 'special';
		}
	};
	walk(root);
	return found;
}

module.exports = { filesBelow };
