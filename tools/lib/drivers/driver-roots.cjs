// tools/lib/drivers/driver-roots.cjs

/**
 * ==============================================================================
 * MODULE: Driver Root Discovery
 * DESCRIPTION:
 * The drivers under apps/ergoptia are the folders that hold a _generated
 * tree and are not the shared one. Gates used to find them by an adapters/
 * folder, which the structure plan empties step by step into the feature
 * folders; _generated stays at every driver's root.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../repo-paths.cjs');

/** The folder every driver holds at its root and the shared tree never names a driver by. */
const MARKER = '_generated';

/**
 * The shared tree's folder name, which is no driver whatever it is called:
 * it also holds a _generated folder.
 */
const SHARED_NAME = path.posix.basename(repoPaths.rel('ergoptia.shared'));

/** Whether a folder below the drivers' root may be a driver. */
const mayBeDriver = (name) => name !== SHARED_NAME && !name.startsWith('_');

/**
 * True when a tracked path, split under apps/ergoptia, is inside a
 * driver's marker folder: ["windows", "_generated", "x.ahk"].
 * @param {string[]} parts The path's segments below the drivers' root.
 * @returns {boolean}
 */
function isDriverMarkerPath(parts) {
	return parts.length >= 3 && parts[1] === MARKER && mayBeDriver(parts[0]);
}

/**
 * The driver folder names under a drivers' root, sorted.
 * @param {string} driversRoot Absolute path of apps/ergoptia.
 * @returns {string[]} The driver names, e.g. ["linux", "macos", "windows"].
 */
function driverNames(driversRoot) {
	return fs
		.readdirSync(driversRoot, { withFileTypes: true })
		.filter(
			(e) =>
				e.isDirectory() &&
				mayBeDriver(e.name) &&
				fs.existsSync(path.join(driversRoot, e.name, MARKER))
		)
		.map((e) => e.name)
		.sort();
}

module.exports = { driverNames, isDriverMarkerPath };
