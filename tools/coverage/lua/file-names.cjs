// tools/coverage/lua/file-names.cjs

/**
 * ==============================================================================
 * MODULE: File Names Of The Lua Coverage
 * DESCRIPTION:
 * The ledger and the reasons name a file through the id its folder has in
 * paths.json, « {ergoptia.shared}/core/… », so a renamed folder moves nothing in
 * them. Everything else handles repository paths.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const { expand, rel } = require('../../lib/repo-paths.cjs');

const FOLDERS = ['ergoptia.macos', 'ergoptia.linux', 'ergoptia.shared', 'packages'];

/** The name a kept file gives a repository path. */
function shorten(file) {
	const id = FOLDERS.find((folder) => file.startsWith(`${rel(folder)}/`));
	if (!id) throw new Error(`${file} is in no folder that holds shipped Lua code`);
	return `{${id}}${file.slice(rel(id).length)}`;
}

/** What a kept file holds, by repository path. */
function readByFile(kept) {
	const { files } = JSON.parse(fs.readFileSync(kept, 'utf8'));
	return Object.fromEntries(Object.entries(files).map(([name, value]) => [expand(name), value]));
}

/** Writes what a kept file holds, by repository path. */
function writeByFile(kept, files) {
	const byName = new Map(Object.entries(files).map(([file, value]) => [shorten(file), value]));
	const named = Object.fromEntries(
		[...byName.keys()].sort().map((name) => [name, byName.get(name)])
	);
	fs.writeFileSync(kept, `${JSON.stringify({ files: named }, null, '\t')}\n`);
}

module.exports = { readByFile, writeByFile };
