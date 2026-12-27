// tools/mutation/broad-equivalents.cjs

/**
 * ==============================================================================
 * MODULE: Broad Equivalents
 * DESCRIPTION:
 * Lists the « equivalent » entries that name several mutants of the present
 * sources.
 *
 * FEATURES & RATIONALE:
 * 1. An entry without its occurrence names every mutant that looks alike: the
 *    same change of the same line text. The run then accepts each of them that
 *    survives, though the reason was written for one, and says 100 %.
 * 2. --check-equivalents cannot see it: an entry is stale only when no mutant it
 *    names survives.
 * 3. The counts are an upper bound: tests may kill the others, or all may be
 *    equivalent. Judge them again without the entry to know.
 *
 * USAGE: node broad-equivalents.cjs [--entries] [<name>.mutation.json …]
 *        without a name, every configuration of the modules folder.
 * Exit: 0 when every entry names one mutant at most, 1 otherwise.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { readConfig } = require('./config.cjs');
const { nameEquivalents } = require('./equivalents.cjs');
const { LISTERS } = require('./lanes.cjs');

const MODULES = path.join(__dirname, 'modules');
const SHOWN = 70;

/** The entries of one file that name several of its mutants, with how many. */
function broadIn(file, entries) {
	const list = LISTERS[path.extname(file)];
	const full = path.join(REPO_ROOT, file);
	if (!list || !fs.existsSync(full)) return [];
	const source = fs.readFileSync(full, 'utf8');
	const lines = source.split('\n');
	const mutants = list(source, file).map((mutant) => ({
		...mutant,
		file,
		text: lines[mutant.line - 1].trim()
	}));
	nameEquivalents(mutants, entries);
	return entries
		.map((entry) => ({
			entry,
			count: mutants.filter((mutant) => mutant.entries.includes(entry)).length
		}))
		.filter(({ count }) => count > 1);
}

/** The broad entries of one configuration, the widest first. */
function broadEntries(config) {
	const byFile = new Map();
	for (const entry of readConfig(config).equivalents)
		byFile.set(entry.file, [...(byFile.get(entry.file) || []), entry]);
	return [...byFile]
		.flatMap(([file, entries]) => broadIn(file, entries))
		.sort((left, right) => right.count - left.count);
}

function main() {
	const named = process.argv.slice(2).filter((argument) => !argument.startsWith('--'));
	const showEntries = process.argv.includes('--entries');
	const configs =
		named.length > 0
			? named
			: fs
					.readdirSync(MODULES)
					.filter((name) => name.endsWith('.mutation.json'))
					.map((name) => path.join(MODULES, name));
	let found = 0;
	for (const config of configs) {
		const broad = broadEntries(config);
		if (broad.length === 0) continue;
		found += broad.length;
		const places = broad.reduce((sum, { count }) => sum + count, 0);
		console.log(
			`${path.basename(config, '.mutation.json')}\t${broad.length} entries\t${places} mutants\twidest ${broad[0].count}`
		);
		if (showEntries)
			for (const { entry, count } of broad)
				console.log(
					`  ${count}\t${entry.file}\t${entry.source.slice(0, SHOWN)}\t${entry.original.slice(0, SHOWN)} -> ${entry.replacement.slice(0, SHOWN)}`
				);
	}
	process.exitCode = found > 0 ? 1 : 0;
}

main();
