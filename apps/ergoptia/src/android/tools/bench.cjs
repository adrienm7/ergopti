// apps/ergoptia/src/android/tools/bench.cjs

/**
 * ==============================================================================
 * MODULE: Android Keyboard Benchmark
 * DESCRIPTION:
 * Measures what the keyboard costs: its start, its first display, a key, a layer,
 * its drawing, its memory (tests/bench/Bench.java, under Robolectric) and the size
 * of its APK, part by part.
 *
 * FEATURES & RATIONALE:
 * 1. Times are those of this computer: they compare two versions, and say nothing
 *    of a phone. What is counted does not depend on the load of the machine.
 * 2. Every time comes with its 95th percentile and its worst: a keyboard is judged
 *    on the key that lags, not on the mean.
 *
 * 3. Budgets only get stricter: tests/budgets.json holds the most of what is counted,
 *    never a time, which a busy machine would fail by chance. --check holds them, and
 *    --tighten lowers them to what was measured.
 *
 * USAGE:  npm run bench:android [-- --no-build] [-- --check | --tighten]
 *                               [-- --against=<file>] [-- --save=<file>]
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('#paths');
const libraries = require('./libraries.cjs');
const { OUT, TEST_APK, run } = require('./build-apk.cjs');
const wordFiles = require('./word-files.cjs');
const { CLASSES, WORDS, asJar, classpath, describeApp, sdkFolder } = require('./run-tests.cjs');

const ANDROID = repoPaths.abs('ergoptia.android');
const BENCH = path.join(OUT, 'bench-classes');
const RESULT = path.join(OUT, 'bench.tsv');
const BUDGETS = path.join(ANDROID, 'tests', 'budgets.json');
const KIB = 1024;
const PERCENT = 100;
/** The folders of the assets that are told apart in the size. */
const PART = /^assets\/(?:[\w-]+(?=\/)|[\w.-]+$)/;

/** Compiles the benchmark and runs it over the classes and the resources of the app. */
function measure() {
	const [api] = libraries.files('api');
	const needed = libraries.files('test').map(asJar);
	fs.rmSync(BENCH, { recursive: true, force: true });
	describeApp(BENCH);
	run('javac', [
		...['-nowarn', '-encoding', 'UTF-8', '-d', BENCH],
		...['-classpath', classpath(needed, api, CLASSES), path.join('tests', 'bench', 'Bench.java')]
	]);
	run('java', [
		// Without this the compiler leaves out some objects, or not, as the load of the machine lets it: no count would hold.
		'-XX:-DoEscapeAnalysis',
		...['-Drobolectric.offline=true', `-Drobolectric.dependency.dir=${sdkFolder()}`],
		...[WORDS, `-Dbench.out=${RESULT}`, '-cp', classpath(BENCH, CLASSES, needed, api)],
		...['org.junit.runner.JUnitCore', 'keyboard.Bench']
	]);
	return fs
		.readFileSync(RESULT, 'utf8')
		.trim()
		.split('\n')
		.map((line) => {
			const [name, unit, ...values] = line.split('\t');
			const [median, high, most, count] = values.map(Number);
			return { name, unit, median, high, most, count };
		});
}

/** What each part of the APK weighs once compressed, the whole file last. */
function sizes(apk) {
	const listed = spawnSync('unzip', ['-v', apk], { encoding: 'utf8' });
	if (listed.status !== 0) throw new Error(`unzip failed: ${listed.stderr || listed.error}`);
	const parts = {};
	for (const line of listed.stdout.split('\n')) {
		const entry = /^\s*\d+\s+\S+\s+(\d+)\s+\S+\s+\S+\s+\S+\s+[0-9a-f]{8}\s+(.+)$/.exec(line);
		if (!entry) continue;
		const part = PART.exec(entry[2])?.[0] ?? (entry[2].endsWith('.dex') ? 'code' : 'resources');
		parts[part] = (parts[part] ?? 0) + Number(entry[1]);
	}
	if (!parts.code) throw new Error(`${apk}: no code was found in it`);
	return [...Object.entries(parts), ['whole file', fs.statSync(apk).size]].map(([name, size]) => ({
		name: `APK: ${name}`,
		unit: 'B',
		median: size,
		high: size,
		most: size,
		count: 1
	}));
}

const shown = (value, unit) =>
	unit === 'B' ? `${(value / KIB).toFixed(1)} KiB` : `${Number(value.toFixed(3))} ${unit}`.trim();

/** The table, beside that of another run when one is given. */
function print(rows, earlier) {
	const before = new Map((earlier ?? []).map((row) => [row.name, row]));
	for (const row of rows) {
		const was = before.get(row.name);
		console.log(
			[
				row.name.padEnd(46),
				...(earlier ? [(was ? shown(was.median, was.unit) : '-').padStart(13)] : []),
				...[row.median, row.high, row.most].map((v) => shown(v, row.unit).padStart(13))
			].join('')
		);
	}
}

/**
 * What costs more than its budget. A budget nothing measured any more is an error too: it would hold nothing.
 * @param {{name: string, unit: string, median: number}[]} rows What was measured.
 * @param {{slack: number, most: Object<string, number>}} budgets The budgets, and the share in percent a count may move by.
 * @returns {string[]} One sentence for each.
 */
function over(rows, { slack, most }) {
	const measured = new Map(rows.map((row) => [row.name, row]));
	return Object.entries(most).flatMap(([name, limit]) => {
		const row = measured.get(name);
		if (!row) return [`${name}: nothing measured it`];
		// A question is a whole number, asked or not: it takes no slack.
		const allowed = row.unit === 'B' ? limit * (1 + slack / PERCENT) : limit;
		return row.median <= allowed
			? []
			: [`${name}: ${shown(row.median, row.unit)}, for ${shown(limit, row.unit)} at most`];
	});
}

/** Lowers each budget to what was measured; none is ever raised. */
function tightened(rows, budgets) {
	const measured = new Map(rows.map((row) => [row.name, row.median]));
	const most = Object.fromEntries(
		Object.entries(budgets.most).map(([name, limit]) => [
			name,
			Math.min(limit, Math.ceil(measured.get(name) ?? limit))
		])
	);
	return { ...budgets, most };
}

/** Holds the budgets, or lowers them. */
function judge(rows, tighten) {
	const budgets = JSON.parse(fs.readFileSync(BUDGETS, 'utf8'));
	if (tighten)
		fs.writeFileSync(BUDGETS, `${JSON.stringify(tightened(rows, budgets), null, '\t')}\n`);
	const costly = over(rows, budgets);
	if (costly.length > 0)
		throw new Error(`The keyboard costs more than its budget:\n  ${costly.join('\n  ')}`);
	console.log(`Budgets: ${Object.keys(budgets.most).length} held.`);
}

function main() {
	const options = {};
	for (const argument of process.argv.slice(2)) {
		const found = /^--(no-build|check|tighten|against|save)(?:=(.+))?$/.exec(argument);
		if (!found || ['against', 'save'].includes(found[1]) !== (found[2] !== undefined))
			throw new Error(
				'usage: bench.cjs [--no-build] [--check | --tighten] [--against=<file>] [--save=<file>]'
			);
		options[found[1]] = found[2] ?? true;
	}
	wordFiles.refuse();
	if (!options['no-build']) run('node', [path.join(__dirname, 'build-apk.cjs'), '--test-key']);
	const rows = [...measure(), ...sizes(path.join(OUT, TEST_APK))];
	const earlier = options.against && JSON.parse(fs.readFileSync(options.against, 'utf8'));
	console.log(`Columns: ${earlier ? 'median before, ' : ''}median, 95th percentile, worst.`);
	print(rows, earlier);
	if (options.save) fs.writeFileSync(options.save, `${JSON.stringify(rows, null, '\t')}\n`);
	if (options.check || options.tighten) judge(rows, options.tighten);
}

if (require.main === module) libraries.runTool(main);

module.exports = Object.freeze({ over, tightened });
