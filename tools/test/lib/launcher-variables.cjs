// tools/test/lib/launcher-variables.cjs

/**
 * ==============================================================================
 * MODULE: Variables Of The Linux Launcher
 * DESCRIPTION:
 * What each path variable of the Linux launcher holds when it runs from a
 * checkout, read from its text: the assignments are followed in order, as the
 * shell follows them.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');

/** The two names of the shared tree, which the launcher sources. */
const FOLDER_NAMES = repoPaths.abs('ergoptia.linux', 'core/fs/engine/common_folder.sh');

/**
 * Resolves the path variables of the launcher.
 * @param {string} code The launcher without its comments.
 * @param {string} launcher Its absolute path.
 * @returns {Map<string, string>} Each variable and its value.
 */
function launcherVariables(code, launcher) {
	const vars = new Map([['SCRIPT_DIR', path.dirname(launcher)]]);
	for (const [, name, value] of fs
		.readFileSync(FOLDER_NAMES, 'utf8')
		.matchAll(/^([A-Z_]+)='([^']+)'$/gm))
		vars.set(name, value);
	for (const line of code.split(/\r?\n/)) {
		// NAME="$(cd "${OTHER}/rel" && pwd -P)" — a walk relative to a known directory.
		let m = line.match(/^\s*([A-Z_]+)="\$\(cd "\$\{([A-Z_]+)\}\/([^"]*)"\s*&&\s*pwd -P\)"/);
		if (m && vars.has(m[2])) {
			vars.set(m[1], path.resolve(vars.get(m[2]), m[3]));
			continue;
		}
		// NAME="${OTHER}" or NAME="${OTHER}/suffix" — a plain composition.
		m = line.match(/^\s*([A-Z_]+)="\$\{([A-Z_]+)\}([^"$]*)"/);
		if (m && vars.has(m[2])) vars.set(m[1], path.join(vars.get(m[2]), m[3]));
		// NAME="${ROOT}/${FOLDER}": the shared tree under either of its names. The
		// launcher keeps the first one that is there, and so does this reading.
		m = line.match(/^\s*([A-Z_]+)="\$\{([A-Z_]+)\}\/\$\{([A-Z_]+)\}"/);
		if (m && vars.has(m[2]) && vars.has(m[3]) && !fs.existsSync(vars.get(m[1]) ?? ''))
			vars.set(m[1], path.join(vars.get(m[2]), vars.get(m[3])));
	}
	return vars;
}

module.exports = { launcherVariables };
