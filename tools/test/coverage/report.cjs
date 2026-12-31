// tools/test/coverage/report.cjs

/**
 * ==============================================================================
 * MODULE: Coverage Report
 * DESCRIPTION:
 * Prints what the checks execute by area, or every place they do not in the files
 * someone is about to test.
 * ==============================================================================
 */

'use strict';

const { KINDS } = require('./ledger.cjs');
const { apartReason, areaOf } = require('./scope.cjs');

const PERCENT = 100;
const COLUMN = 26;

/** « covered/all share », two decimals cut and never rounded up to 100. */
function share(covered, all) {
	if (all === 0) return '-';
	const part = Math.floor((PERCENT * PERCENT * covered) / all) / PERCENT;
	return `${covered}/${all} ${part.toFixed(2)} %`;
}

/** The sums of some files. */
function sumOf(files) {
	const row = KINDS.map((kind) => {
		const all = files.reduce((total, file) => total + file.all[kind], 0);
		const left = files.reduce((total, file) => total + file.left[kind].length, 0);
		return share(all - left, all).padStart(COLUMN);
	});
	return row.join('');
}

/** Prints the checks whose answer is not in the figure. */
function printUnseen({ missing, red, cut, unseen }) {
	for (const [names, words] of [
		[red, 'red, so they cover nothing'],
		[missing, 'never measured'],
		[cut, 'with a report cut short'],
		[unseen, 'only partly seen (a recorder they refuse, a browser this host lacks)']
	])
		if (names.length > 0) console.log(`${names.length} checks ${words}: ${names.join(', ')}`);
}

/** Prints one line for each area, the whole, then what is counted apart from it. */
function printAreas(measured) {
	const counted = measured.files.filter(({ file }) => apartReason(file) === undefined);
	const apart = Map.groupBy(
		measured.files.filter((entry) => !counted.includes(entry)),
		({ file }) => apartReason(file)
	);
	const areas = Map.groupBy(counted, ({ file }) => areaOf(file));
	const rows = [
		...[...areas].sort(([a], [b]) => a.localeCompare(b)),
		['all', counted],
		...[...apart].map(([reason, files]) => [`apart, ${reason}`, files])
	].map(([name, files]) => [`${name} (${files.length})`, files]);
	const width = Math.max(...rows.map(([name]) => name.length)) + 1;
	console.log(''.padEnd(width) + KINDS.map((kind) => kind.padStart(COLUMN)).join(''));
	for (const [name, files] of rows) console.log(name.padEnd(width) + sumOf(files));
	printUnseen(measured);
}

/** Groups neighboring lines: « 3-6, 9 ». */
function rangesOf(lines) {
	const ranges = [];
	for (const line of [...new Set(lines)].sort((a, b) => a - b)) {
		const last = ranges.at(-1);
		if (last && line <= last[1] + 1) last[1] = line;
		else ranges.push([line, line]);
	}
	return ranges.map(([from, to]) => (from === to ? `${from}` : `${from}-${to}`)).join(', ');
}

/** Prints what no check executes in the files whose path holds a text. */
function printPlaces(measured, text) {
	const files = measured.files.filter(({ file }) => file.includes(text));
	if (files.length === 0) throw new Error(`no measured file has ${text} in its path`);
	for (const file of files) {
		console.log(`${file.file}\n ${sumOf([file])}`);
		const { lines, functions, branches } = file.left;
		if (lines.length > 0) console.log(`  lines: ${rangesOf(lines.map(({ line }) => line))}`);
		if (functions.length > 0)
			console.log(
				`  functions: ${functions.map(({ line, name }) => `${name}:${line}`).join(', ')}`
			);
		if (branches.length > 0)
			console.log(`  branches: ${rangesOf(branches.map(({ line }) => line))}`);
	}
	printUnseen(measured);
}

module.exports = { printAreas, printPlaces, share };
