// tools/test/find-unstable-tests.cjs

/**
 * ==============================================================================
 * MODULE: Unstable Test Detector
 * DESCRIPTION:
 * Finds the spellings that make a test answer for the host instead of for the
 * code: a red must mean a defect, on any machine, at any load, in any order.
 *
 * FEATURES & RATIONALE:
 * 1. Each shape has turned a correct driver red here. The message says what to
 *    write instead; the skill `verify-change` explains how to measure a test.
 * 2. Ratchet: the counts of unstable-tests-baseline.json only go down. A rise
 *    names the findings of the files this branch changed.
 * 3. A deliberate use says so on its line or the one above, with a reason:
 *    « host-bound: <why the test needs it> ».
 *
 * USAGE:
 *   node find-unstable-tests.cjs [--list=<shape>] [--update-baseline]
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT, appPath } = require('../lib/paths.cjs');
const { rel } = require('../lib/repo-paths.cjs');
const { nearestMergeBase } = require('../lib/host/merge-bases.cjs');
const { isolatedGitEnv } = require('./lib/isolated-git-env.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { trackedUnder } = require('../lib/drivers/driver-files.cjs');

const ROOT = REPO_ROOT;
const TOOL_TESTS = new RegExp(
	`^${rel('tools.test')}/(?:(?:lib|browser|support|fixtures)/)?[\\w.-]+$`
);
// A test of the tools anywhere below: it may write in no checkout either. A folder it
// made under tools/ was a commit scope to a generator that ran beside it.
const EVERY_TOOL_TEST = new RegExp(`^${rel('tools.test')}/`);
const EVERYWHERE = ['checkout-write', 'fixed-port'];
const BASELINE = path.join(__dirname, 'unstable-tests-baseline.json');
const ALLOWED = /host-bound: \S/;
const LISTED = 40;

const AHK_ELAPSED = String.raw`(?:TickElapsed(?:64)?\([^()]*\)|A_TickCount - [\w.]+\)?(?: & 0xFFFFFFFF\))?)`;

/**
 * Whether an AutoHotkey line waits for a condition, and not for time alone. The line may
 * be quoted: a helper that a test writes ends by its own clock as badly as a test does.
 */
const waitsForCondition = (line) =>
	/^\s*(?:\.\s*)?['"]?\s*(?:while|until|&&|\|\||or\b|and\b)/i.test(line) &&
	/&&|\|\||\band\b|\bor\b/i.test(line);

// A wait of a minute ends only on a real hang.
const HANG_BOUND_MS = 60000;
const HANG_BOUND_NS = HANG_BOUND_MS * 1e6;

// How an AutoHotkey wait spells its bound in milliseconds.
const AHK_BOUNDS = [
	{ exec: (line) => waitsForCondition(line) && ELAPSED_BOUND.exec(line) },
	/(?<!["\w])TickExpired(?:64)?\([^,()]+,\s*(\d+)\)/,
	/\bTestAwaitReceipt\(.*,\s*(\d+)\)/,
	/\b(?:Deadline|Limit)\w*\s*:=\s*A_TickCount\s*\+\s*(\d+)\b/,
	/\b(?:Timeout(?:Ms)?|_TIMEOUT_MS)\s*:=\s*(\d+)\b/
];
const ELAPSED_BOUND = new RegExp(`${AHK_ELAPSED}\\s*<=?\\s*(\\d+)(?!\\s*\\*)\\b`);
// These built-ins take their bound in seconds.
const SECONDS_BOUND = /\b(?:WinWait\w*|ProcessWait\w*)\(.*,\s*[1-9]\d*(?:\.\d+)?\)/;

// A child, a page script or a page wait: « timeout: 1000 », « START_TIMEOUT_MS = 15_000 ».
const JS_BOUND = /\b(?:timeout(?:Ms)?\s*:|\w*TIMEOUT_MS\s*=)\s*([\d_]+)(?!\s*\*|\w)/;

// Below it, a loop watches that nothing happens.
const QUIET_BOUND_MS = 200;

/** Whether a wait's bound, in milliseconds, could end a healthy wait. */
const tooShort = (digits) => Number(digits) >= QUIET_BOUND_MS && Number(digits) < HANG_BOUND_MS;

// How far below its wait a receipt is read.
const RECEIPT_LINES = 10;

/** Whether an AutoHotkey wait for a file's name is followed by one bare read of it. */
function readsByName(line, following) {
	const waited = /^\s*while !FileExist\((.+?)\)(?=\s*(?:&&|and\b|\{|$))/i.exec(line)?.[1];
	if (waited === undefined) return false;
	const bareReads = ['FileRead', 'FSReadUtf8Exact'].flatMap((read) => [
		`${read}(${waited})`,
		`${read}(${waited},`
	]);
	return following.some(
		(next) => !/^\s*(?:\}\s*)?try\b/.test(next) && bareReads.some((read) => next.includes(read))
	);
}

const SHAPES = {
	'receipt-by-name': {
		instead:
			'read it with TestReadPublished, or TestAwaitReceipt in a fixture: the name exists before the file can be opened',
		ahk: readsByName
	},
	'short-deadline': {
		instead:
			'bound the wait with TEST_NATIVE_SETTLE_TIMEOUT_MS, or HANG_BOUND_MS of lib/hang-bound.cjs: it ends as soon as its condition holds',
		ahk: (line) =>
			AHK_BOUNDS.some((bound) => tooShort(bound.exec(line)?.[1])) || SECONDS_BOUND.test(line),
		// libuv's clock counts nanoseconds; a shorter window observes that nothing happens
		lua: (line) => {
			const bound = /\bhrtime\(\)\s*\+\s*(\d+(?:e\d+)?(?:\s*\*\s*1e9)?)(?![\w.])/.exec(line);
			if (!bound) return false;
			const [value, unit = 1] = bound[1].split('*').map(Number);
			return value * unit >= 1e9 && value * unit < HANG_BOUND_NS;
		},
		js: (line) => tooShort(JS_BOUND.exec(line)?.[1].replaceAll('_', ''))
	},
	'wall-clock-budget': {
		instead:
			'count the work (calls, windows, processes) or use TestCostRatio; report times in a bench-* tool',
		ahk: (line) =>
			/\bAssert\w*\(/.test(line) &&
			// A scan of the driver's source quotes a comparison, and makes none.
			!/\b(?:InStr|RegExMatch)\(/.test(line) &&
			new RegExp(
				`(?:${AHK_ELAPSED}|\\b\\w*(?:Elapsed|Slowest|P95|Took)(?:Ms)?)\\s*<=?\\s*(?:\\d|[A-Z_]{4,}\\b(?<!TEST_NATIVE_SETTLE_TIMEOUT_MS))`
			).test(line),
		lua: (line) =>
			/\bassert/.test(line) && /\b\w*(?:elapsed|duration|took)\w*\s*<=?\s*[\d.]/i.test(line),
		js: (line) =>
			/\bassert/.test(line) && /(?:Date|performance)\.now\(\)\s*-\s*\w+\s*<=?/.test(line)
	},
	'fixed-sleep': {
		instead: 'wait for the event the sleep hopes for, or drive the clock the code reads',
		ahk: (line) => /^\s*Sleep\(\s*(?:[2-9]\d|\d{3,})\s*\)/.test(line),
		lua: (line) => /os\.execute\(\s*["']sleep\s/.test(line),
		js: (line) =>
			/await\s+new\s+Promise\(.*setTimeout\(\s*\w+\s*,\s*\d{2,}|\bwaitForTimeout\(/.test(line)
	},
	'fixed-port': {
		instead: 'listen on port 0 and read the port the system gave',
		lua: (line) => /:bind\(\s*["'][^"']+["']\s*,\s*[1-9]\d*/.test(line),
		js: (line) => /\.listen\(\s*[1-9]\d*/.test(line)
	},
	'checkout-write': {
		instead: 'write in a private temporary folder: another run may read this checkout',
		js: (line) =>
			/\b(?:writeFile|appendFile|rm|rename|mkdir)(?:Sync)?\(\s*(?:path\.(?:join|resolve)\(\s*)?(?:ROOT|REPO_ROOT|REPO|repoRoot)\b/.test(
				line
			)
	},
	'unseeded-random': {
		instead: 'draw from a seed the failure prints (lib/stress-plan.cjs seeded())',
		js: (line) => /\bMath\.random\(\)/.test(line)
	}
};

const LANGUAGE = { '.ahk': 'ahk', '.lua': 'lua', '.cjs': 'js', '.js': 'js', '.mjs': 'js' };
const COMMENT = { ahk: /^\s*;/, lua: /^\s*--/, js: /^\s*(?:\/\/|\*|\/\*)/ };

/**
 * Finds the unstable shapes of one source.
 * @param {string} source File text.
 * @param {'ahk'|'lua'|'js'} language Its language.
 * @returns {{shape: string, line: number, text: string}[]}
 */
function findingsOf(source, language) {
	const lines = source.split('\n');
	const findings = [];
	lines.forEach((line, index) => {
		if (COMMENT[language].test(line)) return;
		const above = lines[index - 1];
		if (ALLOWED.test(line) || (COMMENT[language].test(above) && ALLOWED.test(above))) return;
		for (const [shape, rule] of Object.entries(SHAPES))
			if (rule[language]?.(line, lines.slice(index + 1, index + 1 + RECEIPT_LINES)))
				findings.push({ shape, line: index + 1, text: line.trim() });
	});
	return findings;
}

/**
 * Whether a shape is counted in a file.
 * @param {string} file Repository-relative path.
 * @param {string} shape A name of SHAPES.
 * @returns {boolean}
 */
function countsIn(file, shape) {
	if (EVERYWHERE.includes(shape)) return true;
	return !EVERY_TOOL_TEST.test(file) || (TOOL_TESTS.test(file) && !file.endsWith('.js'));
}

/** The tracked or new files of a folder; one that moved would only lower the counts. */
function filesOf(folder) {
	const files = trackedUnder([folder], { untracked: true });
	if (files.length === 0) throw new Error(`no test in ${folder}`);
	return files;
}

/** Every tracked or new test source, with its findings. */
function scan() {
	const trees = ['windows', 'macos', 'linux', 'common'].map((name) =>
		path.relative(ROOT, appPath(name, 'tests')).split(path.sep).join('/')
	);
	const tooling = filesOf('tools').filter((file) => EVERY_TOOL_TEST.test(file));
	const files = [...trees.flatMap(filesOf), ...tooling]
		.filter((file) => LANGUAGE[path.extname(file)] && fs.existsSync(path.join(ROOT, file)))
		// Its own patterns and samples are not tests that vary.
		.filter((file) => !/(?:find|test-find)-unstable-tests\.cjs$/.test(file));
	return {
		files: files.length,
		findings: files.flatMap((file) =>
			findingsOf(fs.readFileSync(path.join(ROOT, file), 'utf8'), LANGUAGE[path.extname(file)])
				.filter(({ shape }) => countsIn(file, shape))
				.map((finding) => ({ file, ...finding }))
		)
	};
}

/** The files this branch changed, or null when it has no known base. */
function changedFiles() {
	const env = isolatedGitEnv();
	const base = nearestMergeBase(
		(args) => spawnSync('git', args, { cwd: ROOT, encoding: 'utf8', env }).stdout,
		'origin/dev',
		'HEAD'
	);
	if (base === '') return null;
	return new Set(gitPaths(ROOT, ['diff', '--name-only', '-z', base], { env }));
}

/** Prints the findings of one shape. */
function list(findings, listed) {
	if (!Object.hasOwn(SHAPES, listed))
		throw new Error(`unknown shape ${listed}: ${Object.keys(SHAPES).join(', ')}`);
	for (const finding of findings.filter(({ shape }) => shape === listed))
		console.log(`${finding.file}:${finding.line}: ${finding.text.slice(0, 160)}`);
}

/** Names what raised each count, in the files this branch changed when it knows them. */
function reportRisen(risen, findings, counts, baseline) {
	const changed = changedFiles();
	for (const shape of risen) {
		const all = findings.filter((finding) => finding.shape === shape);
		const suspects = changed ? all.filter((finding) => changed.has(finding.file)) : all;
		console.error(
			`\n${shape}: ${counts[shape]}, was ${baseline[shape] ?? 0}. Instead, ${SHAPES[shape].instead}.`
		);
		for (const { file, line, text } of (suspects.length > 0 ? suspects : all).slice(0, LISTED))
			console.error(`  ${file}:${line}: ${text.slice(0, 160)}`);
	}
	console.error('\nA use the test needs says why on its line: « host-bound: <reason> ».');
}

/** Writes the counts, which may only fall. */
function updateBaseline(risen, counts, baseline) {
	if (risen.length > 0 && Object.keys(baseline).length > 0)
		throw new Error(`the baseline only goes down; ${risen.join(', ')} rose`);
	fs.writeFileSync(BASELINE, `${JSON.stringify(counts, null, '\t')}\n`);
}

function main(argv) {
	const { files, findings } = scan();
	const listed = argv.find((argument) => argument.startsWith('--list='));
	if (listed) {
		list(findings, listed.slice('--list='.length));
		return 0;
	}
	const shapes = Object.keys(SHAPES);
	const counts = Object.fromEntries(
		shapes.map((shape) => [shape, findings.filter((finding) => finding.shape === shape).length])
	);
	const baseline = fs.existsSync(BASELINE) ? JSON.parse(fs.readFileSync(BASELINE)) : {};
	const risen = shapes.filter((shape) => counts[shape] > (baseline[shape] ?? 0));
	const fallen = shapes.filter((shape) => counts[shape] < (baseline[shape] ?? 0));
	console.log(`Unstable test shapes in ${files} files: ${JSON.stringify(counts)}`);
	if (argv.includes('--update-baseline')) {
		updateBaseline(risen, counts, baseline);
		return 0;
	}
	if (risen.length > 0) reportRisen(risen, findings, counts, baseline);
	else if (fallen.length > 0)
		console.error(
			`\n${fallen.join(', ')} went down: run this tool with --update-baseline and commit it.`
		);
	return risen.length + fallen.length > 0 ? 1 : 0;
}

module.exports = { SHAPES, countsIn, findingsOf, main };

if (require.main === module) process.exitCode = main(process.argv.slice(2));
