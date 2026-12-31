// tools/coverage/phones/screens.cjs

/**
 * ==============================================================================
 * MODULE: Lines Of The iOS Screens The Simulator Runs
 * DESCRIPTION:
 * Adds the measures of the parts of the simulator suite together, and lists by file
 * the lines of the application and of the keyboard that no part ran.
 *
 * FEATURES & RATIONALE:
 * 1. It refuses nothing: these files need a Mac, so no gate of a change could hold
 *    them. It says where a test, or a move to the core, is worth the most.
 * 2. A line is run when any part ran it. A sum of the shares of each part would tell
 *    nothing, since every part runs only some of the tests.
 * 3. The core is left out: swift.cjs measures it on Linux, with every test it has.
 *
 * USAGE: node {tools.coverage}/phones/screens.cjs <file.lcov>...    prints a table in Markdown
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');

/** The folders of the iOS keyboard that need UIKit, in the path of a source on any Mac. */
const SCREENS = /\/ios\/src\/((?:app|keyboard|shared)\/.+)$/;
/** What a record of LCOV begins with: a source, a line with how often it ran. */
const SOURCE = 'SF:';
const LINE = 'DA:';

/**
 * Adds measures together.
 * @param {string[]} records Texts of LCOV, as llvm-cov exports them.
 * @returns {Map<string, Map<number, boolean>>} By file, whether each of its lines that hold code ran.
 */
function added(records) {
	const files = new Map();
	for (const record of records) {
		let lines = null;
		for (const text of record.split('\n')) {
			if (text.startsWith(SOURCE)) {
				const name = SCREENS.exec(text)?.[1];
				if (name && !files.has(name)) files.set(name, new Map());
				lines = name ? files.get(name) : null;
			} else if (lines && text.startsWith(LINE)) {
				const [line, times] = text.slice(LINE.length).split(',').map(Number);
				lines.set(line, times > 0 || lines.get(line) === true);
			}
		}
	}
	if (files.size === 0) throw new Error('no screen of the iOS keyboard was measured');
	return files;
}

/** « 3-5, 9 »: lines that follow each other in the list of those with code are one place. */
function ranges(lines) {
	const places = [];
	let open = null;
	for (const [line, ran] of [...lines].sort(([a], [b]) => a - b)) {
		if (ran) open = null;
		else if (open) open[1] = line;
		else places.push((open = [line, line]));
	}
	return places.map(([from, to]) => (from === to ? `${from}` : `${from}-${to}`)).join(', ');
}

/**
 * The files, those with the most lines no test ran first.
 * @param {Map<string, Map<number, boolean>>} files What added() gave.
 * @returns {string} A table in Markdown.
 */
function tableOf(files) {
	const rows = [...files]
		.map(([name, lines]) => ({
			...{ name, all: lines.size, places: ranges(lines) },
			unrun: [...lines.values()].filter((ran) => !ran).length
		}))
		.sort((a, b) => b.unrun - a.unrun || a.name.localeCompare(b.name));
	const sum = (key) => rows.reduce((total, row) => total + row[key], 0);
	const share = (unrun, all) => (all === 0 ? '' : `${Math.floor((100 * (all - unrun)) / all)} %`);
	return [
		'| Screen of the iOS keyboard | Lines not run | Lines | Run | Which |',
		'| --- | ---: | ---: | ---: | --- |',
		`| **All** | ${sum('unrun')} | ${sum('all')} | ${share(sum('unrun'), sum('all'))} | |`,
		...rows.map(
			({ name, unrun, all, places }) =>
				`| ${name} | ${unrun} | ${all} | ${share(unrun, all)} | ${places} |`
		),
		''
	].join('\n');
}

module.exports = { added, tableOf };

if (require.main === module) {
	const records = process.argv.slice(2);
	if (records.length === 0) throw new Error('usage: screens.cjs <file.lcov>...');
	console.log(tableOf(added(records.map((file) => fs.readFileSync(file, 'utf8')))));
}
