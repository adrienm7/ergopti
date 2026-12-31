// tools/coverage/phones/jacoco.cjs

/**
 * ==============================================================================
 * MODULE: Java Coverage Reader
 * DESCRIPTION:
 * Reads the XML of JaCoCo as the places no test runs, by source file.
 *
 * FEATURES & RATIONALE:
 * 1. A line that ran in part keeps the number of its branches that did not: JaCoCo
 *    counts each side of each condition.
 * 2. Two unrun lines are one block when no line that runs holds code between them.
 * ==============================================================================
 */

'use strict';

const { places } = require('./ledger.cjs');

const FILE = /<sourcefile name="([^"]+)">(.*?)<\/sourcefile>/gs;
const LINE = /<line nr="(\d+)" mi="(\d+)" ci="(\d+)" mb="(\d+)" cb="(\d+)"\/>/g;

/**
 * @param {string} xml JaCoCo's report.
 * @param {Record<string, string>} texts The sources to judge, by file name.
 * @returns {Record<string, object[]>} places() by file name, empty for one its tests run whole.
 */
function read(xml, texts) {
	const found = {};
	const seen = new Set();
	for (const [, name, body] of xml.matchAll(FILE)) {
		if (texts[name] === undefined) continue;
		if (seen.has(name)) throw new Error(`Two sources are named ${name}`);
		seen.add(name);
		const lines = [...body.matchAll(LINE)].map((match) => match.slice(1).map(Number));
		const order = new Map(lines.map(([line], index) => [line, index]));
		const unrun = lines
			.map(([line, missed, ran, branches]) => ({
				line,
				whole: ran === 0 && missed > 0,
				missed: branches
			}))
			.filter(({ whole, missed }) => whole || missed > 0);
		found[name] = places(unrun, (a, b) => order.get(b) === order.get(a) + 1, texts[name]);
	}
	if (seen.size === 0) throw new Error('The report of JaCoCo names none of the sources');
	return found;
}

module.exports = { read };
