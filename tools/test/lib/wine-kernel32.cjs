// tools/test/lib/wine-kernel32.cjs

/**
 * ==============================================================================
 * MODULE: Wine kernel32 Completion
 * DESCRIPTION:
 * Gives a prefix the two time-zone exports Windows has in kernel32 and Wine 9 and
 * 10 lack. Every dated event of the metrics engine calls them, so half of the
 * tests Wine could not pass failed on their absence alone.
 *
 * FEATURES & RATIONALE:
 * 1. Each name is forwarded to Wine's own function without the « Ex » suffix. It
 *    takes the same three arguments, and DYNAMIC_TIME_ZONE_INFORMATION begins
 *    with the TIME_ZONE_INFORMATION it reads. Wine declares the « Ex » functions
 *    in kernelbase too, but as stubs that abort the process.
 * 2. One difference stays: the forward applies the zone's current daylight rules
 *    to every year, where Windows applies the rules of the year converted. Under
 *    UTC, which the hosts use, both agree. The Windows CI checks the rest.
 * 3. Wine prefers its installed library over a prefix's copy that carries its
 *    signature. The completed copy drops it, and the desktops ask for the
 *    prefix's kernel32 first (OVERRIDE).
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const { addExportForwards } = require('./pe-export-forwards.cjs');

const FORWARDS = Object.freeze({
	SystemTimeToTzSpecificLocalTimeEx: 'kernelbase.SystemTimeToTzSpecificLocalTime',
	TzSpecificLocalTimeToSystemTimeEx: 'kernelbase.TzSpecificLocalTimeToSystemTime'
});
const OVERRIDE = 'kernel32=n,b';
// Wine marks its own libraries with this text, after the DOS header.
const SIGNATURE = 'Wine builtin DLL';
const SIGNATURE_AT = 0x40;

/**
 * Completes a prefix's kernel32 in place; one that exports both names is kept.
 * @param {string} file The prefix's system32/kernel32.dll.
 */
function completeKernel32(file) {
	const source = fs.readFileSync(file);
	const completed = addExportForwards(source, FORWARDS);
	if (completed === source) return;
	const signature = completed.toString('latin1', SIGNATURE_AT, SIGNATURE_AT + SIGNATURE.length);
	if (signature !== SIGNATURE) throw new Error(`${file} is not Wine's own kernel32`);
	completed.fill(0, SIGNATURE_AT, SIGNATURE_AT + SIGNATURE.length);
	fs.writeFileSync(file, completed);
}

module.exports = { FORWARDS, OVERRIDE, completeKernel32 };
