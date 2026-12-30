'use strict';
// Judges only the mutants a lot's survivors list leaves « not judged » or « survived ».
// node -r <absolute path>/only-open.cjs tools/mutation/run.cjs <configuration> --file=<file> --shard=i/n --rejudge-unnamed ...
const fs = require('node:fs');
const path = require('node:path');
const root = process.cwd();
const equivalents = require(path.join(root, 'tools/mutation/equivalents.cjs'));
const { expand } = require(path.join(root, 'tools/lib/repo-paths.cjs'));
if (process.argv.includes('--check-equivalents')) throw new Error('only-open.cjs leaves the equivalents out');
const configFile = process.argv.slice(2).find((argument) => !argument.startsWith('--'));
const name = path.basename(configFile, '.mutation.json');
const flat = (text) => text.replace(/\s+/g, ' ');
const key = (file, line, original, replacement) => JSON.stringify([file, Number(line), flat(original), flat(replacement)]);
const wanted = new Set(fs.readFileSync(path.join(root, `docs/plans/mutation-lots/${name}.survivors.tsv`), 'utf8')
	.split('\n').slice(1).filter(Boolean).map((row) => row.split('\t'))
	.filter(([, , state]) => state === 'not judged' || state === 'survived')
	.map(([file, line, , original, replacement]) => key(expand(file), line, original, replacement || '')));
const nameAll = equivalents.nameEquivalents;
equivalents.nameEquivalents = (mutants, entries) => {
	const broad = nameAll(mutants, entries);
	const kept = mutants.filter((m) => m.entries.length === 0 && wanted.has(key(m.file, m.line, m.original, m.replacement)));
	mutants.splice(0, mutants.length, ...kept);
	console.log(`only-open: ${kept.length} mutants kept`);
	return broad;
};
