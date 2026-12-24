// tools/test/test-scroll-notches-single-source.cjs

/**
 * ==============================================================================
 * MODULE: Scroll Notches Single-Source Guard
 * DESCRIPTION:
 * One scroll action turns the wheel by the same number of notches on the three
 * systems. macOS and Linux read [gestures] scroll_action_notches of the timing
 * constants; Windows sends the emit_ahk sequence of actions.toml, a second
 * spelling of the same number. This gate compares them.
 *
 * ROOT CAUSE ENCODED:
 * A catalogue sequence cannot name a constant, so changing the constant alone
 * would leave Windows scrolling by the old amount with every suite green.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const { parse } = require('smol-toml');
const { appPath } = require('../lib/paths.cjs');

const read = (rel) => parse(fs.readFileSync(appPath(rel), 'utf8'));
const notches = read('_shared/core/timing/data/constants.toml').gestures?.scroll_action_notches;
const actions = read('_shared/shortcuts/data/actions/actions.toml').sg_actions;

const DIRECTIONS = {
	scroll_up: 'WheelUp',
	scroll_down: 'WheelDown',
	scroll_left: 'WheelLeft',
	scroll_right: 'WheelRight'
};

const errors = [];
if (!Number.isInteger(notches) || notches < 1)
	errors.push(`[gestures] scroll_action_notches must be a positive integer, got ${notches}`);
for (const [id, wheel] of Object.entries(DIRECTIONS)) {
	const expected = `{${wheel} ${notches}}`;
	const sent = actions[id]?.emit_ahk;
	if (sent !== expected) errors.push(`${id}: emit_ahk is ${sent}, expected ${expected}`);
}

if (errors.length) {
	console.error(`Scroll notches differ between the systems:\n  ${errors.join('\n  ')}`);
	process.exit(1);
}
console.log(`Scroll notches: ${notches} on Windows, macOS and Linux.`);
