// tools/diagnostics/swift_xctest_parts.cjs

/**
 * ==============================================================================
 * MODULE: Launcher XCTest in Parts
 * DESCRIPTION:
 * Builds the launcher's test bundle once, then runs all its tests in three
 * processes side by side and prints one transcript of them.
 *
 * FEATURES & RATIONALE:
 * 1. One process at a time needs about 20 minutes on a hosted Mac, and the step
 *    has 15. Nothing is left out: every listed test belongs to exactly one part,
 *    and a class no part names runs in the last one.
 * 2. The last part holds what touches the desktop (input sources, windows, other
 *    applications), still one test after the other. The tests of the first two
 *    own a home folder and processes of their own.
 * 3. The transcript has the form of one whole run, which every reader of it
 *    knows. Its closing « All tests » lines are written only when each part
 *    closed its own suite and finished exactly the tests it was given; else they
 *    are missing, and swift_xctest_evidence.cjs refuses the run.
 * 4. The last part is printed as it runs. The others are printed after it, and
 *    each transcript is a file meanwhile, for a run that is cut short.
 * ==============================================================================
 */
'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawn, spawnSync } = require('node:child_process');
const { cleanTranscript } = require('./swift_xctest_evidence.cjs');

/** The parts by the start of a class name; the last one takes every other class. */
const PARTS = Object.freeze([
	Object.freeze({ name: 'workers', classes: /^(?:Lease|Managed)/ }),
	Object.freeze({
		name: 'owned',
		classes:
			/^(?:AutomationQuery|InstalledPhysical|OwnedProgram|OwnedRuntime|SuspendedImage|VHIDReport)/
	}),
	Object.freeze({ name: 'desktop', classes: /^/ })
]);

const MAXIMUM_LISTING_BYTES = 64 * 1024 * 1024;
const suiteStart = /^Test Suite 'Selected tests' started at /;
const suiteFinish = /^Test Suite 'Selected tests' (passed|failed) at (.+)$/;
const suiteCount =
	/^\s*Executed (\d+) tests?, with (?:(\d+) tests? skipped and )?(\d+) failures? \((\d+) unexpected\) in ([\d.]+) /;

/** Reads the tests `swift test list` names, and refuses an empty or repeated listing. */
function listedTests(text) {
	const tests = cleanTranscript(text)
		.split('\n')
		.map((line) => /^(\w+)\.(\w+)\/(\w+)$/.exec(line.trim()))
		.filter(Boolean)
		.map(([, module, suite, test]) => ({ module, suite, test }));
	const names = new Set(tests.map(caseName));
	if (!tests.length) throw new Error('The package lists no test.');
	if (names.size !== tests.length) throw new Error('The package lists a test twice.');
	return tests;
}

/** The name XCTest gives a test in its transcript. */
function caseName({ module, suite, test }) {
	return `-[${module}.${suite} ${test}]`;
}

/** Gives each test to the first part that names its class. */
function assign(tests) {
	return PARTS.map((part) => ({
		name: part.name,
		tests: tests.filter(
			({ suite }) => PARTS.find((candidate) => candidate.classes.test(suite)) === part
		)
	})).filter((part) => part.tests.length);
}

/** The classes of one part, as `xctest -XCTest` takes them. */
function selection(part) {
	return [...new Set(part.tests.map(({ module, suite }) => `${module}.${suite}`))].join(',');
}

/** Whether a line opens or closes the suite of one part. */
function rootLines() {
	let counting = false;
	return (line) => {
		if (suiteStart.test(line)) return true;
		if (suiteFinish.test(line)) {
			counting = true;
			return true;
		}
		if (!counting || !line.trim()) return false;
		counting = false;
		return suiteCount.test(line);
	};
}

/** What one part proves: its closed suite over exactly its own tests, or null. */
function receipt(part, transcript) {
	const lines = cleanTranscript(transcript).split('\n');
	const finishes = lines.flatMap((line, index) => (suiteFinish.test(line) ? [index] : []));
	if (lines.filter((line) => suiteStart.test(line)).length !== 1 || finishes.length !== 1)
		return null;
	const count = suiteCount.exec(lines.slice(finishes[0] + 1).find((line) => line.trim()) ?? '');
	const ended = lines.flatMap(
		(line) => /^Test Case '(.+)' (?:passed|failed|skipped) \(/.exec(line)?.[1] ?? []
	);
	const own = new Set(part.tests.map(caseName));
	if (
		!count ||
		Number(count[1]) !== own.size ||
		ended.length !== own.size ||
		!ended.every((name) => own.delete(name))
	)
		return null;
	const [, result, at] = suiteFinish.exec(lines[finishes[0]]);
	return {
		result,
		at,
		tests: Number(count[1]),
		skipped: Number(count[2] ?? 0),
		failures: Number(count[3]),
		unexpected: Number(count[4]),
		seconds: Number(count[5])
	};
}

/** The closing lines of the whole run, in XCTest's own words. */
function closing(receipts) {
	const sum = (key) => receipts.reduce((total, one) => total + one[key], 0);
	const seconds = Math.max(...receipts.map((one) => one.seconds)).toFixed(3);
	const passed = receipts.every((one) => one.result === 'passed');
	const skipped = sum('skipped') ? `${sum('skipped')} tests skipped and ` : '';
	return [
		`Test Suite 'All tests' ${passed ? 'passed' : 'failed'} at ${receipts.at(-1).at}`,
		`\t Executed ${sum('tests')} tests, with ${skipped}${sum('failures')} failures (${sum('unexpected')} unexpected) in ${seconds} (${seconds}) seconds`
	];
}

/** Reads the two folders and the folder of the transcripts. */
function options(args) {
	const read = {};
	for (let index = 0; index < args.length; index += 2) read[args[index]] = args[index + 1];
	const names = ['--package-path', '--scratch-path', '--transcripts'];
	if (args.length !== 2 * names.length || !names.every((name) => read[name]))
		throw new Error(`Expected exactly ${names.join(', ')}, each with a folder.`);
	return {
		swift: ['--package-path', read['--package-path'], '--scratch-path', read['--scratch-path']],
		transcripts: read['--transcripts']
	};
}

/** Runs one command to its end; its output is shown, or given back. */
function command(program, args, capture = false) {
	const done = spawnSync(program, args, {
		encoding: 'utf8',
		maxBuffer: MAXIMUM_LISTING_BYTES,
		stdio: ['ignore', capture ? 'pipe' : 'inherit', 'inherit']
	});
	if (done.error) throw done.error;
	if (done.status !== 0)
		throw new Error(`${program} ${args.slice(0, 2).join(' ')} ended with ${done.status}.`);
	return done.stdout;
}

/** The one test bundle of the build. */
function testBundle(folder) {
	const bundles = fs.readdirSync(folder).filter((name) => name.endsWith('.xctest'));
	if (bundles.length !== 1)
		throw new Error(`Expected one test bundle in ${folder}, found ${bundles.length}.`);
	return path.join(folder, bundles[0]);
}

/** Runs one part behind a terminal of its own, so that each line is written as it comes. */
function runPart(part, bundle, file, onLine) {
	return new Promise((resolve, reject) => {
		const child = spawn(
			'script',
			['-q', '/dev/null', 'xcrun', 'xctest', '-XCTest', selection(part), bundle],
			{ stdio: ['ignore', 'pipe', 'inherit'] }
		);
		const sink = fs.createWriteStream(file);
		let transcript = '';
		let pending = '';
		child.stdout.setEncoding('utf8');
		child.stdout.on('data', (text) => {
			sink.write(text);
			transcript += text;
			const lines = (pending + text).split('\n');
			pending = lines.pop();
			lines.forEach(onLine);
		});
		child.on('error', reject);
		child.on('close', (code, signal) => {
			if (pending) onLine(pending);
			sink.end(() => resolve({ transcript, status: signal ? 1 : code }));
		});
	});
}

/** Builds, runs the parts, prints the whole transcript; its status is that of the worst part. */
async function main(args = process.argv.slice(2), print = (line) => console.log(line)) {
	const { swift, transcripts } = options(args);
	fs.mkdirSync(transcripts, { recursive: true });
	command('swift', ['build', '--build-tests', ...swift]);
	const folder = command('swift', ['build', '--show-bin-path', ...swift], true).trim();
	const parts = assign(
		listedTests(command('swift', ['test', 'list', '--skip-build', ...swift], true))
	);
	const bundle = testBundle(folder);
	const show = () => {
		const isRoot = rootLines();
		return (line) => {
			const text = line.replace(/\r$/, '');
			if (!isRoot(cleanTranscript(text))) print(text);
		};
	};
	for (const part of parts) print(`[XCTest part] ${part.name}: ${part.tests.length} test(s).`);
	print(`Test Suite 'All tests' started at ${new Date().toISOString()}.`);
	const last = parts.length - 1;
	const runs = await Promise.all(
		parts.map((part, index) =>
			runPart(
				part,
				bundle,
				path.join(transcripts, `${part.name}.log`),
				index === last ? show() : () => {}
			)
		)
	);
	runs.slice(0, last).forEach((run) => run.transcript.split('\n').forEach(show()));
	const receipts = parts.map((part, index) => receipt(part, runs[index].transcript));
	parts.forEach((part, index) => {
		if (!receipts[index]) print(`error: the XCTest part ${part.name} did not finish its tests.`);
		if (runs[index].status !== 0)
			print(`[XCTest part] ${part.name} ended with status ${runs[index].status}.`);
	});
	if (receipts.every(Boolean)) closing(receipts).forEach((line) => print(line));
	return Math.max(...runs.map((run) => run.status), receipts.every(Boolean) ? 0 : 1);
}

module.exports = {
	PARTS,
	assign,
	caseName,
	closing,
	listedTests,
	main,
	options,
	receipt,
	selection
};
if (require.main === module)
	main().then(
		(status) => {
			process.exitCode = status;
		},
		(error) => {
			console.log(`error: ${error.message}`);
			process.exitCode = 1;
		}
	);
