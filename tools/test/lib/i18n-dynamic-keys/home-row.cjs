// tools/test/lib/i18n-dynamic-keys/home-row.cjs

/**
 * ==============================================================================
 * MODULE: Home Row Window Key Families
 * DESCRIPTION:
 * The run-time key families of the home row window: its three times with their
 * notes, read from the table the page loops over, and the reasons the shared
 * machine gives for a decision, read from the machine.
 * ==============================================================================
 */

'use strict';

const ctx = require('./context.cjs');

const SCRIPT = ctx.repoRel('lab.ui', 'home_row') + '/script.js';
const MACHINE = ctx.repoRel('ergoptia.shared', 'tap_hold', 'engine', 'home_row.lua');
const PREFIX = 'home_row.';
const WHY = PREFIX + 'why.';

/** Every reason of home_row.lua: what it returns or tells beside a decision. */
function reasons() {
	const machine = ctx.read(MACHINE);
	const names = new Set();
	for (const [, name] of machine.matchAll(/"(?:letter|modifier)", (?:\w+ and )?"(\w+)"/g))
		names.add(name);
	const [, atOnce] = machine.match(/local function letter_at_once\([^)]*\)([\s\S]*?)\nend/);
	for (const [, name] of atOnce.matchAll(/return "(\w+)"/g)) names.add(name);
	return [...names];
}

module.exports = [
	{
		prefix: PREFIX,
		files: [SCRIPT],
		source: 'TIMES of script.js, each with its note',
		keys: () =>
			ctx.literal(SCRIPT, 'TIMES').flatMap((name) => [PREFIX + name, `${PREFIX}${name}_note`])
	},
	{
		prefix: WHY,
		files: [SCRIPT],
		source: 'the reasons of tap_hold/engine/home_row.lua',
		keys: () => ctx.keysOf(WHY, reasons())
	}
];
