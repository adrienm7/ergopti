'use strict';
// Judges only the mutants the configuration names equivalent: the final proof of a lot whose other
// verdicts are known, on a container that has no cache. Loaded before the tool, the tool itself unchanged:
//   node -r <absolute path>/only-equivalents.cjs tools/mutation/run.cjs <configuration> --check-equivalents <usual options>
// « STALE equivalent » is then a true answer: a test kills that mutant, or no mutant reads like the entry.
// The score printed is the one of these mutants alone, never the score of the lot.
const path = require('node:path');
const equivalents = require(path.join(process.cwd(), 'tools/mutation/equivalents.cjs'));
if (!process.argv.includes('--check-equivalents')) throw new Error('only-equivalents.cjs needs --check-equivalents');
const nameAll = equivalents.nameEquivalents;
equivalents.nameEquivalents = (mutants, entries) => {
	const broad = nameAll(mutants, entries);
	const total = mutants.length;
	mutants.splice(0, total, ...mutants.filter((mutant) => mutant.entries.length > 0));
	console.log(`only-equivalents: ${mutants.length} of ${total} mutants are named by an entry`);
	return broad;
};
