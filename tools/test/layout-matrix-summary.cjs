// tools/test/layout-matrix-summary.cjs

/**
 * ==============================================================================
 * MODULE: Layout Matrix Summary
 * DESCRIPTION:
 * Turns the TAP results of the Windows layout matrix (run_all.ahk
 * --module=layout-matrix) into a feature x layout table in Markdown, for the
 * job summary. Columns follow the shared class list
 * (common/tests/fixtures/os_layout_classes.json), rows the
 * matrix cases "layout matrix [<class>] <feature>: <what>".
 *
 *   npm run --silent ci:layout-matrix-summary -- --input <test_results.txt>
 *
 * FEATURES & RATIONALE:
 * 1. A cell is pass, FAIL or n/e (not executed, with the runner's reason);
 *    a class with no case at all shows "-", never pass.
 * 2. Fails when the results hold no matrix case: an empty table would read as
 *    a green matrix. A case of a class the list lacks fails too: no column shows it.
 * 3. A case with several results shows the worst one.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const { shared } = require('../lib/paths.cjs');

const CLASSES = shared('tests', 'fixtures', 'os_layout_classes.json');
const CASE = /^(ok|not ok) \d+ - layout matrix \[([^\]]+)\] ([^:]+): (.*?) \(layout-matrix\)(.*)$/;

// From the best to the worst.
const CELLS = ['pass', 'n/e', 'FAIL'];

/**
 * Builds the Markdown table from TAP text.
 * @param {string} tap The TAP results.
 * @param {{id: string, label: string}[]} classes The layout classes, in column order.
 * @returns {{markdown: string, cases: number, failures: number}}
 */
function summarize(tap, classes) {
	const rows = new Map();
	const known = new Set(classes.map((entry) => entry.id));
	let cases = 0;
	let failures = 0;
	for (const line of tap.split(/\r?\n/)) {
		const match = CASE.exec(line);
		if (!match) continue;
		const [, status, id, feature, what, rest] = match;
		if (!known.has(id)) throw new Error(`no column of the table is for the layout ${id}`);
		const row = `${feature}: ${what}`;
		if (!rows.has(row)) rows.set(row, new Map());
		let cell = 'pass';
		if (status === 'not ok') {
			cell = 'FAIL';
			failures += 1;
		} else if (rest.includes('# SKIP NOT EXECUTED')) cell = 'n/e';
		const before = rows.get(row).get(id);
		if (CELLS.indexOf(cell) >= CELLS.indexOf(before)) rows.get(row).set(id, cell);
		cases += 1;
	}
	const header = `| Feature | ${classes.map((c) => c.label).join(' | ')} |`;
	const rule = `|---|${classes.map(() => '---').join('|')}|`;
	const body = [...rows].map(
		([row, cells]) => `| ${row} | ${classes.map((c) => cells.get(c.id) || '-').join(' | ')} |`
	);
	const markdown = [
		'### Windows layout matrix',
		'',
		header,
		rule,
		...body,
		'',
		`${cases} cases, ${failures} failed.`,
		''
	].join('\n');
	return { markdown, cases, failures };
}

function main() {
	const index = process.argv.indexOf('--input');
	if (index < 0 || !process.argv[index + 1]) {
		console.error('usage: layout-matrix-summary.cjs --input <test_results.txt>');
		process.exit(2);
	}
	const classes = JSON.parse(fs.readFileSync(CLASSES, 'utf8')).classes;
	const { markdown, cases } = summarize(fs.readFileSync(process.argv[index + 1], 'utf8'), classes);
	process.stdout.write(markdown);
	if (cases === 0) {
		console.error('The results hold no layout matrix case.');
		process.exit(1);
	}
}

if (require.main === module) main();
module.exports = { summarize };
