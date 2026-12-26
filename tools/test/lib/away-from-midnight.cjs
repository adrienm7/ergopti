/**
 * tools/test/lib/away-from-midnight.cjs
 *
 * ==============================================================================
 * MODULE: Away From Midnight (test helper)
 *
 * DESCRIPTION:
 * Puts the process and its children in a zone where it is about noon. A test and
 * the script it runs each read the date: they then read the same one, however
 * long the run. Require it before any date is read.
 *
 * FEATURES & RATIONALE:
 * 1. Windows is left alone: its scripts take the zone from the system, never from
 *    the environment.
 * ==============================================================================
 */

'use strict';

if (process.platform !== 'win32') {
	const behind = new Date().getUTCHours() - 12;
	process.env.TZ = `Etc/GMT${behind < 0 ? '' : '+'}${behind}`;
}

/** Today in the date format of the field reports. */
function today() {
	const now = new Date();
	return [
		now.getFullYear(),
		String(now.getMonth() + 1).padStart(2, '0'),
		String(now.getDate()).padStart(2, '0')
	].join('-');
}

module.exports = { today };
