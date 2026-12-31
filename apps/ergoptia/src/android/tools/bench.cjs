// apps/ergoptia/src/android/tools/bench.cjs

/**
 * ==============================================================================
 * MODULE: Android Keyboard Benchmark
 * DESCRIPTION:
 * Measures what the keyboard costs: its start, its first display, a key, a layer,
 * its drawing, its memory (tests/bench/Bench.java, under Robolectric), its pages, an
 * hour of typing and what it does once hidden (Pages.java), and the size of its APK,
 * part by part.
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
 * 4. The same work allocates more or less from one Java to another, in the shadows of
 *    Robolectric: the budgets name the Java they were counted with, and are held with
 *    no other.
 * 5. The complete app is weighed too, but for its fonts, which carried-files.cjs weighs: it was checked to be the light
 *    one with its files.
 * 6. --where also tells, for each step, which lines allocate and which take the time.
 *
 * USAGE:  npm run bench:android [-- --no-build] [-- --where] [-- --check | --tighten]
 *                               [-- --against=<file>] [-- --save=<file>]
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('#paths');
const carriedFiles = require('./carried-files.cjs');
const libraries = require('./libraries.cjs');
const { RAW_APK, withFiles } = require('./build-apk.cjs');
const {
	CLASSES,
	PLACES,
	asJar,
	beside,
	classpath,
	describeApp,
	sdkFolder
} = require('./run-tests.cjs');
const { OUT, run } = require('./run-tool.cjs');

const ANDROID = repoPaths.abs('ergoptia.android');
const BENCH = path.join(OUT, 'bench-classes');
const BUDGETS = path.join(ANDROID, 'tests', 'budgets.json');
const KIB = 1024;
const PERCENT = 100;
/** The folders of the assets that are told apart in the size. */
const PART = /^assets\/(?:[\w-]+(?=\/)|[\w.-]+$)/;

/** The two benchmarks: what typing costs, then its pages, an hour of it and what goes on once it is hidden. */
const PARTS = ['Bench', 'Pages'];
/** Where the recorder of Java writes for « --where », and how many lines are told for each step. */
const recording = (part) => path.join(OUT, `bench-${part}.jfr`);
const WHERE_LINES = 25;
/**
 * What the recorder keeps: a sample of the allocations, each with the weight of those it stands for, and where the
 * processor is. Every allocation would take six minutes and two gigabytes.
 */
const SAMPLED = `<?xml version="1.0" encoding="UTF-8"?>
<configuration version="2.0">
	<event name="jdk.ObjectAllocationSample"><setting name="enabled">true</setting><setting name="throttle">3000/s</setting><setting name="stackTrace">true</setting></event>
	<event name="jdk.ExecutionSample"><setting name="enabled">true</setting><setting name="period">10 ms</setting></event>
</configuration>
`;

/**
 * How the benchmarks run, so that a count is the same from one run to the next. Without the first, the compiler leaves
 * out some objects, or not, as the load of the machine lets it. The usual collector counts whole regions of memory, and
 * the serial one leaves dead space between two cleanings unless it packs at each: the same code cost up to 90 KB more or
 * less, near a budget.
 */
const COUNTED = ['-XX:-DoEscapeAnalysis', '-XX:+UseSerialGC', '-XX:MarkSweepAlwaysCompactCount=1'];

/** Runs one of the benchmarks, and reads what it printed. */
async function runPart(part, entries, where) {
	const result = path.join(OUT, `bench-${part}.tsv`);
	const settings = path.join(OUT, 'bench.jfc');
	const recorder = where
		? [
				'-XX:FlightRecorderOptions=stackdepth=96',
				`-XX:StartFlightRecording=settings=${settings},filename=${recording(part)}`
			]
		: [];
	fs.rmSync(result, { force: true });
	const failure = await beside(part, [
		...COUNTED,
		...recorder,
		...['-Drobolectric.offline=true', `-Drobolectric.dependency.dir=${path.join(OUT, 'sdk')}`],
		...[...PLACES, `-Dbench.out=${result}`, '-cp', classpath(entries)],
		...['org.junit.runner.JUnitCore', `keyboard.${part}`]
	]);
	if (failure) throw new Error(failure);
	return fs
		.readFileSync(result, 'utf8')
		.trim()
		.split('\n')
		.map((line) => {
			const [name, unit, ...values] = line.split('\t');
			const [median, high, most, count] = values.map(Number);
			return { name, unit, median, high, most, count };
		});
}

/** Compiles the benchmarks and runs both at once over the classes and the resources of the app. */
async function measure(where) {
	const [api] = libraries.files('api');
	const needed = libraries.files('test').map(asJar);
	fs.rmSync(BENCH, { recursive: true, force: true });
	describeApp(BENCH);
	sdkFolder();
	fs.writeFileSync(path.join(OUT, 'bench.jfc'), SAMPLED);
	run('javac', [
		...['-nowarn', '-encoding', 'UTF-8', '-d', BENCH],
		...['-classpath', classpath(needed, api, CLASSES)],
		...[...PARTS, 'Where'].map((name) => path.join('tests', 'bench', `${name}.java`))
	]);
	const rows = await Promise.all(
		PARTS.map((part) => runPart(part, [BENCH, CLASSES, ...needed, api], where))
	);
	if (where)
		for (const part of PARTS)
			run('java', ['-cp', BENCH, 'keyboard.Where', recording(part), String(WHERE_LINES)]);
	return rows.flat();
}

/** What each part of the light APK weighs once compressed, the whole file last, before it is signed. */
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
	return [...Object.entries(parts), ['light', fs.statSync(apk).size]].map(([name, size]) => ({
		name: `APK: ${name}`,
		unit: 'B',
		median: size,
		high: size,
		most: size,
		count: 1
	}));
}

/** How the budgets name the complete app without its fonts. */
const FONTLESS = 'complete (fontless)';

/** What the complete app weighs without its fonts, made from the light one just measured with the files of every language. */
async function completeSize() {
	const secret = fs.readFileSync(path.join(OUT, carriedFiles.TRIAL_KEY));
	const key = crypto.createPublicKey(secret).export({ type: 'spki', format: 'der' });
	const { size } = fs.statSync(path.join(OUT, await withFiles(key.toString('base64'))));
	return {
		name: `APK: ${FONTLESS}`,
		unit: 'B',
		median: size,
		high: size,
		most: size,
		count: 1
	};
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
			: [`${name}: ${shown(row.median, row.unit)}, for ${shown(allowed, row.unit)} at most`];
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

/**
 * The version of Java a « java -version » tells.
 * @param {string} said What it printed.
 * @returns {number} Its major version.
 */
function javaOf(said) {
	const found = /version "(\d+)/.exec(said);
	if (!found) throw new Error(`no version of Java in: ${said}`);
	return Number(found[1]);
}

/** Refuses to count with another Java than the budgets. */
function refuseOtherJava({ java }, used) {
	if (used !== java)
		throw new Error(`The budgets are counted with Java ${java}; this one is ${used}.`);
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

async function main() {
	const options = {};
	for (const argument of process.argv.slice(2)) {
		const found = /^--(no-build|check|tighten|where|against|save)(?:=(.+))?$/.exec(argument);
		if (!found || ['against', 'save'].includes(found[1]) !== (found[2] !== undefined))
			throw new Error(
				'usage: bench.cjs [--no-build] [--where] [--check | --tighten] [--against=<file>] [--save=<file>]'
			);
		options[found[1]] = found[2] ?? true;
	}
	carriedFiles.refuse();
	if (options.check || options.tighten)
		refuseOtherJava(
			JSON.parse(fs.readFileSync(BUDGETS, 'utf8')),
			javaOf(spawnSync('java', ['-version'], { encoding: 'utf8' }).stderr)
		);
	if (!options['no-build']) run('node', [path.join(__dirname, 'build-apk.cjs'), '--test-key']);
	const rows = [
		...(await measure(options.where)),
		// The light one whatever the build makes last: the complete one is made from it.
		...sizes(path.join(OUT, RAW_APK)),
		await completeSize()
	];
	const earlier = options.against && JSON.parse(fs.readFileSync(options.against, 'utf8'));
	console.log(`Columns: ${earlier ? 'median before, ' : ''}median, 95th percentile, worst.`);
	print(rows, earlier);
	if (options.save) fs.writeFileSync(options.save, `${JSON.stringify(rows, null, '\t')}\n`);
	if (options.check || options.tighten) judge(rows, options.tighten);
}

if (require.main === module) libraries.runTool(main);

module.exports = Object.freeze({ BUDGETS, javaOf, over, refuseOtherJava, tightened });
