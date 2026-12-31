// tools/mutation/equivalent_places.cjs

/**
 * ==============================================================================
 * MODULE: Check of the Places of the Equivalents
 * DESCRIPTION:
 * Refuses a listed equivalent that names no change of the present sources, or whose
 * « occurrence » moved since its place was recorded (places.cjs).
 *
 * FEATURES & RATIONALE:
 * 1. The places stand beside the lists, one record per configuration in places/: the
 *    lists are edited on many branches at once, and a line more in each entry would
 *    make all of them conflict.
 * 2. A file is listed again only when its text, its entries or the tool changed since
 *    the record: listing them all takes over a minute, and needs Go, Python and
 *    PowerShell.
 * 3. Two entries naming one change are refused: the reason of one would go on
 *    excusing it after the other was corrected or taken out.
 * 4. --write never blesses a number that moved. The remedy is to judge the change the
 *    reason describes, to correct the number, and to run the check again. --judged
 *    records the numbers as they stand, for a list whose every moved entry was judged.
 *
 * USAGE: node equivalent_places.cjs [--write [--judged]] [<name>.mutation.json …]
 *        without a name, every configuration of the modules folder.
 * Exit: 0 when every entry names its own change, 1 otherwise.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT, expand } = require('../lib/repo-paths.cjs');
const { CONFIG_SUFFIX } = require('./config.cjs');
const { LISTERS } = require('./lanes.cjs');
const { memo } = require('./memo.cjs');
const {
	digest,
	judgeNumbers,
	lookKey,
	marksByLook,
	packPlaces,
	unpackPlaces
} = require('./places.cjs');

const MODULES = path.join(__dirname, 'modules');
const RECORDS = path.join(__dirname, 'places');
const SEEN_LENGTH = 16;
const SHOWN = 70;
// What decides which mutants a text of each language has, and so what a number counts.
const NODE_LISTER = ['node-mutants.cjs'];
const TEXT_LISTER = ['mutants.cjs', 'tokens.cjs', 'ahk-syntax.cjs'];
const LISTER_FILES = {
	'.lua': TEXT_LISTER,
	'.ahk': TEXT_LISTER,
	'.py': ['python_mutants.py'],
	'.go': ['go/main.go', 'go/module.go', 'go/operators.go', 'go/weave.go'],
	'.sh': ['shell-mutants.cjs', 'tokens.cjs'],
	'.ps1': ['powershell_mutants.cjs', 'powershell_mutants.ps1'],
	'.cjs': NODE_LISTER,
	'.mjs': NODE_LISTER,
	'.js': NODE_LISTER
};

/**
 * The digest of what lists a language: a change there makes its files be listed again.
 * @param {string} extension The extension of its files.
 * @param {string} [folder] Where the listers stand.
 */
const listerState = (extension, folder = __dirname) =>
	digest(
		LISTER_FILES[extension].map((file) => fs.readFileSync(path.join(folder, file), 'utf8')),
		SEEN_LENGTH
	);
const presentLister = memo((extension) => listerState(extension));

/** The entries of a configuration by the file they name, spelled as the list spells it. */
function entriesByFile(config) {
	const byFile = new Map();
	for (const entry of JSON.parse(fs.readFileSync(config)).equivalents || [])
		byFile.set(entry.file, [...(byFile.get(entry.file) || []), entry]);
	return byFile;
}

/** The entries of one file by look: the entry, and the numbers given to it. */
function looksOf(entries) {
	const looks = new Map();
	for (const entry of entries) {
		const key = lookKey(entry);
		if (!looks.has(key)) looks.set(key, { entry, numbers: [], count: 0 });
		looks.get(key).count += 1;
		if (entry.occurrence !== undefined) looks.get(key).numbers.push(entry.occurrence);
	}
	return looks;
}

/** « 7 is 5 now », or that the place is gone. */
const told = ([from, to]) =>
	to === undefined
		? `${from} is gone or not to be told from its neighbors`
		: `${from} is ${to} now`;

/** The numbers several entries give, or that they give none. */
function repeated(numbers) {
	const twice = numbers.filter((number, index) => numbers.indexOf(number) !== index);
	return twice.length > 0 ? `occurrence ${[...new Set(twice)].join(', ')}` : 'without a number';
}

/** Judges the entries of one file against its present text. */
function judgeFile({ source, mutants, entries, known }) {
	const marks = marksByLook(source, mutants);
	const faults = [];
	const places = {};
	for (const [key, { entry, numbers, count }] of looksOf(entries)) {
		const present = marks.get(key) || [];
		const highest = Math.max(1, ...numbers);
		const recorded = known?.places[key];
		const former = recorded && unpackPlaces(recorded);
		const { state, moves } = numbers.length > 0 ? judgeNumbers(former, numbers, present) : {};
		if (new Set(numbers).size < numbers.length || count > Math.max(1, numbers.length))
			faults.push({ kind: 'twice', entry, text: repeated(numbers) });
		if (state === 'moved') faults.push({ kind: 'moved', entry, text: moves.map(told).join(', ') });
		else if (highest > present.length)
			faults.push({
				kind: 'nothing',
				entry,
				text: numbers.length > 0 ? `${highest} of ${present.length}` : 'no such change'
			});
		else if (state === 'new')
			faults.push({ kind: 'new', entry, text: 'its place is not recorded' });
		if (numbers.length > 0)
			places[key] = packPlaces({ named: numbers.sort((a, b) => a - b), marks: present });
	}
	return { faults, places };
}

/**
 * Checks one configuration.
 * @param {string} config Its path.
 * @param {object|null} record What was recorded for it.
 * @returns {{faults: object[], record: object, listed: number}} The faults, the record the
 *   present text gives, and how many files had to be listed.
 */
function checkConfig(config, record) {
	const faults = [];
	const files = {};
	let listed = 0;
	for (const [name, entries] of entriesByFile(config)) {
		const file = expand(name);
		const source = fs.readFileSync(path.join(REPO_ROOT, file), 'utf8');
		const named = entries.map((entry) => [lookKey(entry), entry.occurrence]);
		const lister = presentLister(path.extname(file));
		const seen = digest([lister, source, named], SEEN_LENGTH);
		const known = record?.files[name];
		if (known?.seen === seen) {
			files[name] = known;
			continue;
		}
		listed += 1;
		const mutants = LISTERS[path.extname(file)](source, file);
		const judged = judgeFile({ source, mutants, entries, known });
		faults.push(...judged.faults.map((fault) => ({ ...fault, file })));
		files[name] = { seen, places: judged.places };
	}
	return { faults, record: { files }, listed };
}

/** Which faults keep a record from being written: a place never recorded is what it is for. */
const refuses = (judged) => (fault) =>
	['nothing', 'twice'].includes(fault.kind) || (fault.kind === 'moved' && !judged);

/** One fault, as a line. */
function describe({ kind, entry, file, text }) {
	const cut = (value) => value.replace(/\s+/g, ' ').slice(0, SHOWN);
	const kinds = {
		moved: 'MOVED',
		nothing: 'NAMES NOTHING',
		twice: 'NAMED TWICE',
		new: 'NOT RECORDED'
	};
	return (
		`${kinds[kind]} ${file}: ${cut(entry.original)} -> ${cut(entry.replacement) || '(removed)'} ` +
		`in « ${cut(entry.source)} »: ${text}`
	);
}

const readRecord = (file) => (fs.existsSync(file) ? JSON.parse(fs.readFileSync(file)) : null);

/** The configurations of a folder. */
const configsIn = (folder) =>
	fs
		.readdirSync(folder)
		.filter((name) => name.endsWith(CONFIG_SUFFIX))
		.map((name) => path.join(folder, name));

/**
 * Checks some configurations, and writes their records when asked.
 * @param {{configs?: string[], records?: string, write?: boolean, judged?: boolean}} [options]
 * @returns {{faults: string[], listed: number, written: number}} What is refused, as lines.
 */
function checkPlaces({
	configs = configsIn(MODULES),
	records = RECORDS,
	write = false,
	judged = false
} = {}) {
	const result = { faults: [], listed: 0, written: 0 };
	for (const config of configs) {
		const name = path.basename(config, CONFIG_SUFFIX);
		const file = path.join(records, `${name}.json`);
		const known = readRecord(file);
		const { faults, record, listed } = checkConfig(config, known);
		result.listed += listed;
		const kept = write ? faults.filter(refuses(judged)) : faults;
		result.faults.push(...kept.map((fault) => `${name}: ${describe(fault)}`));
		const text = `${JSON.stringify(record, null, '\t')}\n`;
		if (!write || kept.length > 0 || text === `${JSON.stringify(known, null, '\t')}\n`) continue;
		fs.mkdirSync(records, { recursive: true });
		fs.writeFileSync(file, text);
		result.written += 1;
	}
	return result;
}

function main() {
	const options = process.argv.slice(2).filter((argument) => argument.startsWith('--'));
	const unknown = options.filter((option) => !['--write', '--judged'].includes(option));
	if (unknown.length > 0) throw new Error(`unknown option ${unknown[0]}`);
	const named = process.argv.slice(2).filter((argument) => !argument.startsWith('--'));
	const { faults, listed, written } = checkPlaces({
		configs: named.length > 0 ? named : undefined,
		write: options.includes('--write'),
		judged: options.includes('--judged')
	});
	faults.forEach((fault) => console.log(fault));
	console.log(`${faults.length} refused, ${listed} file(s) listed, ${written} record(s) written`);
	process.exitCode = faults.length > 0 ? 1 : 0;
}

if (require.main === module) main();

module.exports = { checkPlaces, listerState };
