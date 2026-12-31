// tools/test/coverage/checks.cjs

/**
 * ==============================================================================
 * MODULE: Measured Checks
 * DESCRIPTION:
 * Lists what the coverage is measured with: every check of the JavaScript suite
 * that runs on this system, then what CI runs on its own: the browser suites and the
 * installers of the Linux layouts.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const { loadInventory } = require('../lib/js-feature-inventory.cjs');
const { expectedSeconds } = require('../lib/unit-durations.cjs');

const BROWSER = /^test:browser:/;
// These read a built site, which this command does not build.
const NEEDS_BUILD = / build(?: |$)/;
const BROWSER_SECONDS = 60;
// Started by verify-change and by a workflow of its own, not by the suite.
const OUTSIDE_THE_SUITE = ['test:xkb'];
// The suite's own checks go first: they answer sooner, and for more sources.
const LAST = 0;
// Recording slows a check, and a host that runs one per core slows it again.
const LIMIT_FACTOR = 12;
const MIN_LIMIT_SECONDS = 900;
const SCRIPT = /\.[cm]?js$/;

const limitOf = (seconds) => Math.max(MIN_LIMIT_SECONDS, seconds * LIMIT_FACTOR) * 1000;

/**
 * Lists the checks.
 * @param {string} root The checkout.
 * @returns {{id: string, cmd: string, args: string[], exclusive: boolean, seconds: number, limitMs: number}[]}
 */
function coverageChecks(root) {
	const suite = loadInventory(root)
		.checks.filter(({ platforms }) => !platforms || platforms.includes(process.platform))
		.map(({ id, cmd, args, exclusive }) => {
			const seconds = expectedSeconds('js', id);
			return { id, cmd, args, exclusive: Boolean(exclusive), seconds, limitMs: limitOf(seconds) };
		});
	const { scripts } = require(path.join(root, 'package.json'));
	const apart = Object.entries(scripts)
		.filter(
			([name, command]) =>
				OUTSIDE_THE_SUITE.includes(name) || (BROWSER.test(name) && !NEEDS_BUILD.test(command))
		)
		.map(([id, command]) => {
			const args = command.split(' ').slice(1);
			if (!args.some((argument) => SCRIPT.test(argument)))
				throw new Error(`${id} starts no script this command can run`);
			const own = { cmd: '$NODE_EXECUTABLE', args, exclusive: false };
			return { id, ...own, seconds: LAST, limitMs: limitOf(BROWSER_SECONDS) };
		});
	return [...suite, ...apart];
}

module.exports = { coverageChecks };
