// tools/lib/modules/reached-folders.cjs

/**
 * ==============================================================================
 * MODULE: Reached Folders
 * DESCRIPTION:
 * The crowded folders whose bare names may stand in a file. anchored-names.cjs reads
 * a file once per folder with patterns of its own, so a map of many folders ends only
 * when each file asks the few that can change it.
 * ==============================================================================
 */

'use strict';

const posix = require('node:path').posix;
const { namedFolders } = require('./path-rewrites.cjs');

/** The folder of a moved file, when the file only went deeper in it. */
const keptFolder = ([folder, to]) => (to.startsWith(`${folder}/`) ? [folder] : []);

/**
 * The crowded folders that can change a file; asking every folder of every file left a
 * map of 1,900 files running. They are:
 * - its own;
 * - one with a file that went deeper in it, which the text names and says the folder of,
 *   by the last segment or the id every spelling of it holds. Python climbs to it unsaid;
 * - one whose modules a Python file with a line on its path names or imports.
 * @param {string} text
 * @param {string} oldFile Its path before the split.
 * @param {object} context As followNames takes it.
 * @returns {string[]} In the order of the map.
 */
function reachedFolders(text, oldFile, context) {
	const { exists, folders, ids, places } = context;
	context.idsOf ??= Map.groupBy(Object.keys(ids), (id) => ids[id]);
	context.kept ??= new Set(
		[...places].map(([from, to]) => [posix.dirname(from), to]).flatMap(keptFolder)
	);
	const isPython = oldFile.endsWith('.py');
	const extendsPath = isPython && text.includes('sys.path.insert(');
	const words = extendsPath && text.match(/(?<=(?:\bfrom|\bimport|,)[ \t]+)\w+/g);
	const imports = [...new Set(words || [])];
	const named = namedFolders(text, places);
	const says = (folder) =>
		isPython ||
		text.includes(posix.basename(folder)) ||
		(context.idsOf.get(folder) || []).some((id) => text.includes(id));
	return folders.filter(
		(folder) =>
			folder === posix.dirname(oldFile) ||
			(named.has(folder) && (extendsPath || (context.kept.has(folder) && says(folder)))) ||
			imports.some((name) => exists(`${folder}/${name}.py`))
	);
}

module.exports = { reachedFolders };
