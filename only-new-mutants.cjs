'use strict';
// Judges only the mutants the lister left out until 29 December, for a lot whose other verdicts are kept
// on its page. Loaded before the tool, from the root of the checkout, the tool itself unchanged:
//   node -r <absolute path>/only-new-mutants.cjs tools/mutation/run.cjs <configuration> <usual options>
// It reads docs/plans/mutation-lots/statement-hole.new-mutants.tsv and names what it no longer finds.
// Not with --check-equivalents: the listed equivalents out of the list would read « not re-run ».
// The « STALE equivalent » lines it leads to mean nothing: the entries' mutants are not in the list.
// The score printed is the one of these mutants alone, never the score of the lot.
const fs = require('node:fs');
const path = require('node:path');
const root = process.cwd();
const equivalents = require(path.join(root, 'tools/mutation/equivalents.cjs'));
const configFile = process.argv.slice(2).find((argument) => !argument.startsWith('--'));
const name = path.basename(configFile, '.mutation.json');
const { expand } = require(path.join(root, 'tools/lib/repo-paths.cjs'));
const rows = fs
	.readFileSync(path.join(root, 'docs/plans/mutation-lots/statement-hole.new-mutants.tsv'), 'utf8')
	.split('\n')
	.slice(1)
	.filter(Boolean)
	.map((row) => row.split('\t'))
	.filter(([configuration]) => configuration === name);
const filtered = process.argv.some((argument) => argument.startsWith('--file='));
const flat = (text) => text.replace(/\s+/g, ' ').trim().slice(0, 100);
const look = (file, operator, original, replacement, occurrence) =>
	JSON.stringify([file, operator, flat(original), flat(replacement), Number(occurrence) || 0]);
const NOTHING = '(removed)';
const nameAll = equivalents.nameEquivalents;
equivalents.nameEquivalents = (mutants, entries) => {
	const broad = nameAll(mutants, entries);
	const files = new Set(mutants.map((mutant) => mutant.file));
	const alike = Map.groupBy(mutants, (m) => look(m.file, m.operator, m.original, m.replacement, m.occurrence));
	const chosen = new Set();
	const lost = [];
	let asked = 0;
	for (const [, folder, line, operator, original, replacement, occurrence] of rows) {
		const file = expand(folder);
		if (!files.has(file)) {
			if (!filtered) lost.push(`${file}:${line} (file not in the configuration)`);
			continue;
		}
		asked += 1;
		// The code may have moved since: the nearest line that reads the same.
		const [nearest] = (alike.get(look(file, operator, original, replacement === NOTHING ? '' : replacement, occurrence)) || [])
			.filter((mutant) => !chosen.has(mutant))
			.sort((a, b) => Math.abs(a.line - line) - Math.abs(b.line - line));
		if (nearest) chosen.add(nearest);
		else lost.push(`${file}:${line} ${original} -> ${replacement}`);
	}
	mutants.splice(0, mutants.length, ...mutants.filter((mutant) => chosen.has(mutant)));
	console.log(`only-new-mutants: ${chosen.size} of ${asked} rows found; look by hand at the others:`);
	for (const text of lost) console.log(`  ${text}`);
	return broad;
};
