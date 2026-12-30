// tools/coverage/lua/run.cjs

/**
 * ==============================================================================
 * MODULE: Lua Coverage
 * DESCRIPTION:
 * Measures which files, functions and lines of the shipped Lua code (macOS,
 * Linux and shared) no test runs.
 *
 * USAGE:
 *     npm run coverage:lua -- --report=<json>          # every test, both drivers
 *     npm run coverage:lua -- --check                  # refuses a line more than the ledger, or a stale reason
 *     npm run coverage:lua -- --shrink                 # writes what is left into the ledger
 *     npm run coverage:lua -- --driver=linux --tests=<list> --file=<part of a path>
 *
 * --report writes { "<file>": { lines, functions, unrunLines, unrunFunctions } }.
 * --driver measures one driver only. --tests runs the listed test files of that
 * driver (paths relative to it, one per line). --file prints the unrun lines of
 * the files whose path holds that text. --jobs=<n> bounds the shards at once.
 * --check and --shrink measure everything: a part of the suites would always
 * find more unrun lines than the whole.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT } = require('../../lib/repo-paths.cjs');
const { combine, total } = require('./combine.cjs');
const { writeByFile } = require('./file-names.cjs');
const { LEDGER, compare, readLedger, shrink } = require('./ledger.cjs');
const { explain, readReasons } = require('./reasons.cjs');
const { record } = require('./record.cjs');
const { DRIVERS } = require('./sources.cjs');

const SWITCHES = ['check', 'shrink'];
const VALUES = ['report', 'driver', 'tests', 'file', 'jobs', 'log'];

function parseArguments(argv) {
	const options = {};
	for (const argument of argv) {
		if (SWITCHES.includes(argument.slice(2))) {
			options[argument.slice(2)] = true;
			continue;
		}
		const [, name, value] = /^--(\w+)=(.+)$/.exec(argument) || [];
		if (!VALUES.includes(name)) throw new Error(`Invalid argument: ${argument}`);
		options[name] = value;
	}
	if (options.driver && !DRIVERS.includes(options.driver))
		throw new Error(`--driver is one of ${DRIVERS.join(', ')}`);
	if (options.tests && !options.driver) throw new Error('--tests needs its --driver');
	if ((options.check || options.shrink) && options.driver)
		throw new Error('the ledger is read against both drivers and every test');
	return options;
}

/** A sorted list of numbers as ranges: 1-3, 7. */
function ranges(numbers) {
	const parts = [];
	for (const number of numbers) {
		const last = parts.at(-1);
		if (last && last[1] === number - 1) last[1] = number;
		else parts.push([number, number]);
	}
	return parts.map(([from, to]) => (from === to ? `${from}` : `${from}-${to}`)).join(', ');
}

const share = (all, unrun) => (all === 0 ? '100.00' : (100 - (100 * unrun) / all).toFixed(2));

/** One line saying a total. */
function sentence(name, sum) {
	return (
		`${name}: ${share(sum.lines, sum.unrunLines)} % of ${sum.lines} lines (${sum.unrunLines} unrun), ` +
		`${share(sum.functions, sum.unrunFunctions)} % of ${sum.functions} functions ` +
		`(${sum.unrunFunctions} unrun), ${sum.files} files`
	);
}

/** Reads a measure against the ledger. @returns {boolean} Whether no file got worse. */
function checkLedger(judged) {
	const { worse, better } = compare(judged, readLedger());
	for (const { file, count, measured, admitted, at } of worse)
		console.log(
			`WORSE ${file}: ${measured} ${count} no test runs, ${admitted} admitted: ${ranges(at)}`
		);
	if (better.length > 0)
		console.log(
			`${better.length} count(s) went down: npm run coverage:lua -- --shrink writes them.`
		);
	return worse.length === 0;
}

/**
 * Reads a measure against the reasons.
 * @returns {boolean} Whether every reason still names code no test runs.
 */
function checkReasons(judged) {
	const read = (file) => fs.readFileSync(path.join(REPO_ROOT, file), 'utf8');
	const { open, explained, stale } = explain(judged, readReasons(), read);
	const of = (kind) => explained.filter((block) => block.kind === kind).length;
	console.log(
		`${open.length + explained.length} unrun block(s): ${of('unreachable')} kept though no input ` +
			`reaches them, ${of('machine')} only a real machine runs, ${of('copied')} a test runs from a copy, ` +
			`${open.length} without a reason.`
	);
	for (const { file, source } of stale)
		console.log(`STALE ${file}: "${source}" starts no block that no test runs.`);
	return stale.length === 0;
}

async function main(argv) {
	const options = parseArguments(argv);
	const chosen = options.tests
		? fs.readFileSync(options.tests, 'utf8').split('\n').filter(Boolean)
		: null;
	const { ran, red, logs } = await record({
		driver: options.driver,
		files: chosen || undefined,
		jobs: options.jobs ? Number(options.jobs) : undefined
	});
	if (options.log && logs.length > 0) fs.writeFileSync(options.log, logs.join('\n'));
	const judged = combine(ran);
	if (options.report) fs.writeFileSync(options.report, JSON.stringify(judged));
	for (const [file, found] of Object.entries(judged))
		if (options.file && file.includes(options.file)) {
			console.log(sentence(file, total([found])));
			console.log(`  lines: ${ranges(found.unrunLines)}`);
			console.log(`  functions: ${found.unrunFunctions.join(', ')}`);
		}
	console.log(sentence('all', total(Object.values(judged))));
	for (const file of red) console.log(`RED ${file}`);
	if (options.shrink) writeByFile(LEDGER, shrink(judged, readLedger()));
	if (!options.check) return 0;
	const agreed = [checkLedger(judged), checkReasons(judged)].every(Boolean);
	// A test red under the hook ran less than it does: its gaps would not be real ones.
	return red.length === 0 && agreed ? 0 : 1;
}

if (require.main === module)
	main(process.argv.slice(2)).then(
		(status) => {
			process.exitCode = status;
		},
		(error) => {
			console.error(error);
			process.exitCode = 1;
		}
	);
