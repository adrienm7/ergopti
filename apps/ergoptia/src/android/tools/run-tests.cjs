// apps/ergoptia/src/android/tools/run-tests.cjs

/**
 * ==============================================================================
 * MODULE: Android Keyboard Tests
 * DESCRIPTION:
 * Builds the app with a throwaway key, then runs its suites over the very classes
 * and resources of that build: EngineCheck (the hotstrings against the web engine,
 * every layout on every board) and every *Test.java (the keyboard under Robolectric,
 * without a phone). JaCoCo measures them all, and the lint of Android
 * (lint-app.cjs) reads the sources first.
 *
 * FEATURES & RATIONALE:
 * 1. Coverage only rises: tests/coverage.json holds the least share of lines and
 *    branches, of the whole and of each class, and --raise raises it to what was
 *    measured. It also says why some lines cannot run.
 * 2. No network once the libraries are kept: Robolectric runs offline.
 * 3. The keyboard keeps the budgets of tests/budgets.json (bench.cjs), lowered by --raise.
 * 4. A download the network refused has its own exit code (libraries.cjs).
 * 5. The build is watched: a shared file it reads and android-app.cjs does not name
 *    fails the run, since a change to that file would test nothing.
 * 6. One worker per core takes the suites one after the other from a shared queue
 *    (Suites.java), the longest file first; a suite nobody finished fails the run.
 * 7. --classes prints what is left to test in each class, the least tested first.
 *
 * USAGE:  npm run test:android [-- --raise | --classes]
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const { spawn, spawnSync } = require('node:child_process');
const repoPaths = require('#paths');
const { reaches } = require(repoPaths.abs('tools.lib', 'android-app.cjs'));
const carriedFiles = require('./carried-files.cjs');
const libraries = require('./libraries.cjs');
const { lint } = require('./lint-app.cjs');
const { OUT, run } = require('./run-tool.cjs');

const ANDROID = repoPaths.abs('ergoptia.android');
/** The word engine's own folder: its data, and the stories every driver answers. */
const DICTIONARY = repoPaths.abs('dictionary.package');
/** The classes that draw the pictures of the site. */
const PICTURES = Object.freeze(
	fs
		.readdirSync(path.join(ANDROID, 'tests', 'pictures'))
		.map((file) => path.join('tests', 'pictures', file))
);
const REPLAY = path.join(DICTIONARY, 'tests', 'android', 'unit', 'ReplayLearnedCases.java');
/** Tells a test where the build wrote the files of the languages. */
const WORDS = `-Dergopti.words=${path.join(OUT, carriedFiles.FOLDER)}`;
/** Tells a test where the cases of typing are, which the iPhone replays too. */
const TYPING = `-Dergopti.typing=${path.join(repoPaths.abs('packages'), 'features', 'hotstrings', 'tests', 'common', 'unit')}`;
/** The same for a sign typed over a selection. */
const TOUCH = `-Dergopti.touch=${path.join(repoPaths.abs('packages'), 'features', 'touch-keyboard', 'tests', 'android', 'unit')}`;
/** Tells a test where the shared packages are, whose vectors every system replays. */
const PACKAGES = `-Dergopti.packages=${repoPaths.abs('packages')}`;
/** Tells a test where the shared cases of layouts and casing are, which the iPhone and the shared core replay too. */
const CORPUS = `-Dergopti.corpus=${path.join(repoPaths.abs('ergoptia.shared'), 'tests', 'corpus')}`;
const CLASSES = path.join(OUT, 'classes');
const TESTS = path.join(OUT, 'test-classes');
/** The pages of the coverage, which hold scripts of JaCoCo: outside the sources our checks read. */
const REPORT = path.join(repoPaths.REPO_ROOT, 'node_modules', '.cache', 'android-coverage');
const FLOOR = path.join(ANDROID, 'tests', 'coverage.json');
/** Coverage moves by a branch or two with the time of day and the order of the suites. */
const SLACK = 0.2;
const PERCENT = 100;
/** Reads the files of PHONE_FILES_FOLDER as the application that will download them, and does nothing else. */
const PUBLISHED = '--published';
const PUBLISHED_SUITE = 'PublishedFilesTest';
const KEYS = ['lines', 'branches'];
/** The lines or branches of one class that may run or not from one run to the next. */
const VARYING = 2;
/** The packages of the app: the keyboard, and the engines of the dictionary, tap-hold, shortcuts and workflows modules. */
const OURS =
	'keyboard.*:ergopti.dictionary.*:ergopti.taphold.*:ergopti.shortcuts.*:ergopti.workflows.*';
/**
 * The quick compiler alone, with room for what it compiles: alone, Java gives it 48 MB, which the longest worker filled
 * and then failed at random. And the files Android's own classes close through a private field of Java.
 */
const QUICK = [
	'-XX:TieredStopAtLevel=1',
	'-XX:ReservedCodeCacheSize=240m',
	'--add-opens=java.base/java.io=ALL-UNNAMED'
];
/**
 * The four workers held 10 to 13 GB, and Linux killed one on a machine of 14. The pictures the tests draw are outside
 * Java's own memory: they are only given back when Java cleans, which it put off as long as it had room, and Linux kept
 * a pool of them for each thread. With less room, one pool or two, and a cleaning after each suite (Suites.java), the
 * four hold half of that, in the same time.
 */
const LEAN = ['-Xmx1g', '-XX:+UseSerialGC'];
const POOLS = { MALLOC_ARENA_MAX: '2' };
/** Installed packages, how Node resolves a module, and the watch itself. */
const IGNORED = /(?:^|\/)(?:node_modules\/|package\.json$)|read-watch\.cjs$/;
const classpath = (...entries) => entries.flat().join(path.delimiter);

/** Builds the app and holds what it reads to the inputs its gates know. */
function buildWatched() {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-android-reads-'));
	const before = { ...process.env };
	const watcher = repoPaths.abs('tools.test', 'lib', 'read-watch.cjs');
	try {
		Object.assign(process.env, {
			NODE_OPTIONS: `${before.NODE_OPTIONS || ''} --require ${JSON.stringify(watcher)}`,
			ERGOPTI_READ_WATCH: folder,
			ERGOPTI_READ_WATCH_ROOTS: repoPaths.REPO_ROOT
		});
		run('node', [path.join(__dirname, 'build-apk.cjs'), '--test-key']);
		const lists = fs.readdirSync(folder);
		const read = new Set(
			lists.flatMap((name) => JSON.parse(fs.readFileSync(path.join(folder, name), 'utf8')))
		);
		if (read.size < 10) throw new Error('The watch saw no read of the build: it proves nothing');
		const unknown = [...read].filter((file) => !IGNORED.test(file) && !reaches(file));
		if (unknown.length > 0)
			throw new Error(`The build reads files android-app.cjs does not name: ${unknown.join(', ')}`);
	} finally {
		for (const name of ['NODE_OPTIONS', 'ERGOPTI_READ_WATCH', 'ERGOPTI_READ_WATCH_ROOTS'])
			if (before[name] === undefined) delete process.env[name];
			else process.env[name] = before[name];
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

/** A library a class path accepts: an Android archive holds its classes in a jar of its own. */
function asJar(file) {
	if (!file.endsWith('.aar')) return file;
	const folder = path.join(OUT, 'archives', path.basename(file, '.aar'));
	fs.mkdirSync(folder, { recursive: true });
	run('jar', ['--extract', '--file', file, 'classes.jar'], folder);
	return path.join(folder, 'classes.jar');
}

/** What Robolectric reads of the app: its resources, its assets and its manifest. */
function describeApp(classes = TESTS) {
	const file = path.join(classes, 'com', 'android', 'tools', 'test_config.properties');
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(
		file,
		[
			`android_merged_manifest=${path.join(OUT, 'AndroidManifest.xml')}`,
			`android_merged_assets=${path.join(OUT, 'assets')}`,
			`android_merged_resources=${path.join(OUT, 'res')}`,
			`android_resource_apk=${path.join(OUT, 'raw.apk')}`,
			'android_custom_package=keyboard',
			''
		].join('\n')
	);
}

/** The folder where Robolectric finds the Android it runs, and nothing else. */
function sdkFolder() {
	const folder = path.join(OUT, 'sdk');
	fs.rmSync(folder, { recursive: true, force: true });
	fs.mkdirSync(folder, { recursive: true });
	for (const file of libraries.files('sdk'))
		fs.symlinkSync(file, path.join(folder, path.basename(file)));
	return folder;
}

/** The rows of JaCoCo's table, without R: aapt writes that one and nothing of ours is in it. */
function classRows(csv) {
	const [head, ...lines] = csv
		.trim()
		.split('\n')
		.map((line) => line.split(','));
	return lines
		.map((line) => Object.fromEntries(head.map((name, column) => [name, line[column]])))
		.filter((row) => !/^R(?:\.|$)/.test(row.CLASS));
}

/** The lines or branches of some rows: how many ran, how many exist, and the share in percent. */
function tally(rows, what) {
	const sum = (name) => rows.reduce((total, row) => total + Number(row[name]), 0);
	const covered = sum(`${what}_COVERED`);
	const all = covered + sum(`${what}_MISSED`);
	return { covered, all, share: all ? Number(((PERCENT * covered) / all).toFixed(1)) : PERCENT };
}

/** The share of lines and of branches the suites ran, from JaCoCo's table of the classes. */
function measured(csv) {
	const rows = classRows(csv);
	return { lines: tally(rows, 'LINE').share, branches: tally(rows, 'BRANCH').share };
}

/**
 * The same shares for each class of a source file, its inner classes counted with it.
 * @param {string} csv JaCoCo's table.
 * @returns {{name: string, lines: object, branches: object}[]} The most left to test first.
 */
function byClass(csv) {
	const groups = Map.groupBy(classRows(csv), (row) => row.CLASS.split('.')[0]);
	const left = ({ lines, branches }) =>
		lines.all - lines.covered + (branches.all - branches.covered);
	return [...groups]
		.map(([name, rows]) => ({
			name,
			lines: tally(rows, 'LINE'),
			branches: tally(rows, 'BRANCH')
		}))
		.sort((a, b) => left(b) - left(a) || a.name.localeCompare(b.name));
}

/** Prints what each class still lacks. */
function printClasses(csv) {
	const cell = ({ covered, all, share }) => `${share} % (${covered}/${all})`.padStart(20);
	console.log(`${'Class'.padEnd(16)}${'Lines'.padStart(20)}${'Branches'.padStart(20)}`);
	for (const { name, lines, branches } of byClass(csv))
		console.log(`${name.padEnd(16)}${cell(lines)}${cell(branches)}`);
}

/**
 * What fell under its floor: the whole, then each class, so that none loses its tests while others gain some.
 * @param {string} csv JaCoCo's table.
 * @param {{lines: number, branches: number, classes: Object<string, {lines: number, branches: number}>}} floor
 * @returns {string[]} One line for each fall.
 */
function fallen(csv, floor) {
	const whole = measured(csv);
	const falls = KEYS.filter((key) => whole[key] < floor[key] - SLACK).map(
		(key) => `${key}: ${whole[key]} %, at least ${floor[key]} % before`
	);
	for (const { name, ...now } of byClass(csv))
		for (const key of KEYS) {
			const least = floor.classes[name]?.[key];
			// A small class falls by several percent for one branch that hung on the time of day.
			if (least !== undefined && now[key].covered + VARYING < (least * now[key].all) / PERCENT)
				falls.push(`${name} ${key}: ${now[key].share} %, at least ${least} % before`);
		}
	return falls;
}

/** The floor with everything that rose; a class that is gone leaves it. */
function raised(csv, floor) {
	const higher = (now, before) =>
		Object.fromEntries(KEYS.map((key) => [key, Math.max(before?.[key] ?? 0, now[key])]));
	const classes = byClass(csv).map(({ name, lines, branches }) => [
		name,
		higher({ lines: lines.share, branches: branches.share }, floor.classes[name])
	]);
	classes.sort(([a], [b]) => a.localeCompare(b));
	return { ...floor, ...higher(measured(csv), floor), classes: Object.fromEntries(classes) };
}

/** Holds the coverage to its floor, or raises the floor. */
function judge(csv, raise) {
	const floor = JSON.parse(fs.readFileSync(FLOOR, 'utf8'));
	const { lines, branches } = measured(csv);
	console.log(`Coverage: ${lines} % of the lines, ${branches} % of the branches.`);
	const falls = fallen(csv, floor);
	if (falls.length > 0)
		throw new Error(
			`Fewer tested than before: add tests for what this change adds\n${falls.join('\n')}`
		);
	if (raise) fs.writeFileSync(FLOOR, `${JSON.stringify(raised(csv, floor), null, '\t')}\n`);
}

/**
 * Why a program that ended failed, or an empty text.
 * @param {string} name What it is.
 * @param {number|null} status Its exit code.
 * @param {string|null} signal What stopped it from outside.
 * @returns {string}
 */
function ending(name, status, signal) {
	if (status === 0) return '';
	if (signal === 'SIGKILL')
		return `${name} was killed by the system, almost always because the machine had no memory left: its suites did not fail, they did not end`;
	return `${name} failed (${status ?? signal})`;
}

/**
 * Runs a Java program beside the others and prints what it said once it ends.
 * @param {string} name What it is, for its errors.
 * @param {string[]} args Its arguments.
 * @returns {Promise<string>} The reason it failed, or an empty text.
 */
function beside(name, args) {
	return new Promise((resolve, reject) => {
		const child = spawn('java', args, { cwd: ANDROID, env: { ...POOLS, ...process.env } });
		const said = [];
		for (const stream of [child.stdout, child.stderr]) stream.on('data', (part) => said.push(part));
		child.on('error', reject);
		child.on('close', (status, signal) => {
			process.stdout.write(Buffer.concat(said));
			resolve(ending(name, status, signal));
		});
	});
}

/**
 * The suites of Robolectric, the longest first so that no worker ends alone with it: their text tells, that of
 * the class they share with others included.
 */
function suiteNames() {
	const folder = path.join(ANDROID, 'tests', 'unit');
	const size = (name) => {
		const text = fs.readFileSync(path.join(folder, `${name}.java`), 'utf8');
		const parent = /^public (?:abstract )?class \w+ extends (\w+)/m.exec(text)?.[1];
		return text.length + (parent && parent !== name ? size(parent) : 0);
	};
	return fs
		.readdirSync(folder)
		.filter((file) => file.endsWith('Test.java'))
		.map((file) => path.basename(file, '.java'))
		.sort((a, b) => size(b) - size(a) || a.localeCompare(b));
}

/**
 * What the workers left in the queue: every suite must have run at least one test, and left none out.
 * @param {string} queue Their folder.
 * @param {string[]} names The suites they were given.
 * @returns {{lines: string[], problems: string[]}} One line per suite, and what is wrong.
 */
function readQueue(queue, names) {
	const lines = [];
	const problems = [];
	for (const name of names) {
		const file = path.join(queue, name);
		const text = fs.existsSync(file) ? fs.readFileSync(file, 'utf8') : '';
		const [ran, failed, ignored, ms] = text.split(' ').map(Number);
		if (!text) problems.push(`${name} did not finish`);
		else if (ran === 0) problems.push(`${name} has no test`);
		else if (ignored > 0) problems.push(`${name} leaves ${ignored} out`);
		else if (failed > 0) problems.push(`${name}: ${failed} of ${ran} failed`);
		if (text) lines.push(`${name}: ${ran} tests in ${(ms / 1000).toFixed(1)} s`);
	}
	return { lines, problems };
}

/**
 * Deletes the coverage records of earlier runs. JaCoCo adds to a record that exists: one a
 * full disk had cut stopped every later report, and a whole one lent its coverage to them.
 * @param {string} folder Where the runs write.
 */
function dropRecords(folder) {
	for (const name of fs.readdirSync(folder))
		if (/^coverage-(?:engine|suites-\d+)\.exec$/.test(name)) fs.rmSync(path.join(folder, name));
}

/**
 * Runs suites, as many at a time as there are cores, and returns their records.
 * @param {string} agent What records the coverage.
 * @param {string} screens The class path of the suites.
 * @param {string[]} names Those to run.
 * @param {string} [engine] The class path of the engine alone, checked beside every suite.
 */
async function runSuites(agent, screens, names, engine) {
	const queue = path.join(OUT, 'queue');
	fs.rmSync(queue, { recursive: true, force: true });
	fs.mkdirSync(queue);
	dropRecords(OUT);
	const records = [];
	// Robolectric loads the app's classes from bytes, which JaCoCo leaves out unless told otherwise.
	const watch = (name) => {
		records.push(path.join(OUT, `coverage-${name}.exec`));
		return `-javaagent:${agent}=destfile=${records.at(-1)},includes=${OURS},inclnolocationclasses=true`;
	};
	const sdk = sdkFolder();
	// The quick compiler alone: a worker ends before the slower one pays for itself (48 s against 64).
	const workers = Array.from(
		{ length: Math.min(os.availableParallelism(), names.length) },
		(_, i) =>
			beside(`Worker ${i + 1}`, [
				...[watch(`suites-${i + 1}`), ...QUICK, ...LEAN, '-Drobolectric.offline=true'],
				...[`-Drobolectric.dependency.dir=${sdk}`, '-cp', screens],
				...[
					`-Dergopti.dictionary=${DICTIONARY}`,
					WORDS,
					TYPING,
					TOUCH,
					PACKAGES,
					CORPUS,
					'keyboard.Suites',
					queue,
					...names
				]
			])
	);
	if (engine)
		workers.push(
			beside('EngineCheck', [
				...[watch('engine'), '-cp', engine, 'keyboard.EngineCheck'],
				repoPaths.abs('layouts.registry')
			])
		);
	const failures = (await Promise.all(workers)).filter(Boolean);
	const { lines, problems } = readQueue(queue, names);
	console.log(lines.join('\n'));
	if (failures.length + problems.length > 0) throw new Error([...problems, ...failures].join('\n'));
	return records;
}

async function main() {
	const [option, ...rest] = process.argv.slice(2);
	if (rest.length > 0 || !['--raise', '--classes', PUBLISHED, undefined].includes(option))
		throw new Error(`usage: run-tests.cjs [--raise | --classes | ${PUBLISHED}]`);
	const isPublished = option === PUBLISHED;
	if (isPublished && !process.env.PHONE_FILES_FOLDER)
		throw new Error(`${PUBLISHED}: PHONE_FILES_FOLDER is not set, so there is nothing to read`);
	carriedFiles.refuse();
	const [api] = libraries.files('api');
	const [agent, reporter] = libraries.files('coverage');
	if (isPublished) run('node', [path.join(__dirname, 'build-apk.cjs'), '--test-key']);
	else {
		buildWatched();
		lint();
	}
	const needed = libraries.files('test').map(asJar);
	fs.rmSync(TESTS, { recursive: true, force: true });
	fs.mkdirSync(path.join(OUT, 'shots'), { recursive: true });
	describeApp();
	const suites = fs.readdirSync(path.join(ANDROID, 'tests', 'unit'));
	run('javac', [
		...['-nowarn', '-encoding', 'UTF-8', '-d', TESTS],
		...['-classpath', classpath(needed, api, CLASSES)],
		...suites.map((file) => path.join('tests', 'unit', file)),
		// Never run here: compiled, so that the pictures of the site follow the source they draw.
		...PICTURES,
		REPLAY
	]);
	const screens = classpath(TESTS, CLASSES, needed, api);
	if (isPublished) {
		await runSuites(agent, screens, [PUBLISHED_SUITE]);
		return;
	}
	const records = await runSuites(agent, screens, suiteNames(), classpath(api, CLASSES, TESTS));
	const table = path.join(OUT, 'coverage.csv');
	const report = spawnSync(
		'java',
		[
			...['-jar', reporter, 'report', ...records, '--classfiles', CLASSES, '--csv', table],
			...['--sourcefiles', path.join(ANDROID, 'src'), '--html', REPORT]
		],
		{ encoding: 'utf8' }
	);
	if (report.status !== 0) throw new Error(`JaCoCo failed: ${report.stderr}`);
	const csv = fs.readFileSync(table, 'utf8');
	if (option === '--classes') printClasses(csv);
	judge(csv, option === '--raise');
	const bench = option === '--raise' ? '--tighten' : '--check';
	run('node', [path.join(__dirname, 'bench.cjs'), '--no-build', bench]);
}

if (require.main === module) libraries.runTool(main);

module.exports = Object.freeze({
	CLASSES,
	PICTURES,
	WORDS,
	asJar,
	beside,
	byClass,
	classpath,
	describeApp,
	dropRecords,
	ending,
	fallen,
	measured,
	raised,
	readQueue,
	sdkFolder
});
