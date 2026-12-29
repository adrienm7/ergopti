#!/usr/bin/env node
// tools/mutation/in-memory/run.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Measure in Memory
 * DESCRIPTION:
 * The command line of measure.cjs, for a lot of the modules folder.
 *
 * USAGE:
 *   node run.cjs <lot>.in-memory.json
 *       [--file=<part of a source's path>] [--workers=<count>]
 *       [--again] [--report] [--sample=<count>] [--replay=<count>]
 *
 *   --again    forgets the verdicts kept in .mutation-cache/in-memory/ (needed
 *              after a change of a helper the tests share).
 *   --report   prints what the kept verdicts say and judges nothing.
 *   --sample   judges that many unjudged mutants of each source, drawn at random.
 *   --replay   asks for that many random kills of each source again, each in
 *              new processes.
 * It ends with 1 when a mutant is open or unjudged, a listed equivalent is
 * killed or gone, or a replayed kill is not one.
 *
 * LOT FILE:
 *   lot          its name
 *   tests        folders and files of node:test files
 *   sources      [{file, mode: "memory" | "fresh", tests: a pattern of their names}]
 *   equivalents  the TSV that lists them (store.cjs)
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { REPO_ROOT, expand } = require('../../lib/repo-paths.cjs');
const { measure } = require('./measure.cjs');

const FLAGS = ['again', 'report'];
const COUNTS = ['workers', 'sample', 'replay'];

/** The options and the lot file of the command line. */
function parseArguments(argv) {
	const options = { workers: os.availableParallelism() };
	for (const argument of argv) {
		const [name, value] = argument.replace(/^--/, '').split('=');
		if (!argument.startsWith('--') && !options.lot) options.lot = argument;
		else if (FLAGS.includes(name) && value === undefined) options[name] = true;
		else if (COUNTS.includes(name) && /^[1-9]\d*$/.test(value)) options[name] = Number(value);
		else if (name === 'file' && value) options.only = value;
		else throw new Error(`unknown argument ${argument}`);
	}
	if (!options.lot) throw new Error('name a <lot>.in-memory.json');
	return options;
}

/** A lot file, beside the other lots or where it is said to be. */
function readLot(name) {
	const file = fs.existsSync(name) ? name : path.join(__dirname, '..', 'modules', name);
	const lot = JSON.parse(fs.readFileSync(file, 'utf8'));
	return {
		...lot,
		root: REPO_ROOT,
		expand,
		cache: path.join(REPO_ROOT, '.mutation-cache', 'in-memory', lot.lot),
		equivalents: fs.readFileSync(path.join(REPO_ROOT, expand(lot.equivalents)), 'utf8')
	};
}

async function main() {
	const options = parseArguments(process.argv.slice(2));
	const { summaries, replays } = await measure(readLot(options.lot), {
		...options,
		log: (line) => console.log(line)
	});
	console.table(summaries.map(({ wrong, ...counts }) => counts));
	for (const line of summaries.flatMap(({ wrong }) => wrong)) console.log(line);
	for (const { file, replayed, refuted } of replays) {
		console.log(`${file}: ${replayed - refuted.length} of ${replayed} kills confirmed`);
		for (const line of refuted) console.log(`  not a kill: ${line}`);
	}
	const done = summaries.every(({ wrong, unjudged }) => wrong.length === 0 && unjudged === 0);
	process.exitCode = done && replays.every(({ refuted }) => refuted.length === 0) ? 0 : 1;
}

// An end asked for from outside goes through « exit », which ends the test processes.
for (const name of ['SIGINT', 'SIGTERM']) process.once(name, () => process.exit(1));

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
