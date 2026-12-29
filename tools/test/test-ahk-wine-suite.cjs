// tools/test/test-ahk-wine-suite.cjs

/**
 * The Windows suite's run under Wine: how results are read, which reds block, and
 * the ledger of the tests Wine cannot pass.
 *
 * ROOT CAUSE: verify-change deferred every AutoHotkey gate on a Linux host and
 * test:ahk-parse printed a skip that counted as a pass, so a reserved word kept
 * the whole Windows suite from loading for several pushes. These checks fail if a
 * Linux host stops running the gate, if a crash hides a test, or if the ledger
 * grows or keeps an entry that is no longer needed.
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const vm = require('node:vm');
const { createRequire } = require('node:module');
const repoPaths = require('../lib/repo-paths.cjs');
const suite = require('./run-ahk-wine-suite.cjs');
const batches = require('./lib/wine-batch-results.cjs');
const ledger = require('./lib/ahk-wine-ledger.cjs');
const { bootProblem, foreignErrors } = require('./lib/wine-boot.cjs');
const wine = require('./lib/wine-host.cjs');
const { pinnedNodeVersion } = require('./lib/host-toolchain.cjs');
const { addExportForwards, readExports } = require('./lib/pe-export-forwards.cjs');
const { FORWARDS, completeKernel32 } = require('./lib/wine-kernel32.cjs');
const { removeLeftRunners } = require('./lib/private-runners.cjs');
const { filesUnder } = require('../lib/drivers/driver-files.cjs');
const { runnerPath } = require('../lib/drivers/driver-tests.cjs');

// The ledger's size. It only goes down: a red test is fixed, never listed.
const LEDGER_CEILING = 400;

// ==================================================
// ==================================================
// ======= 1/ Reading a run =========================
// ==================================================
// ==================================================

const root = `Z:\\repo\\${repoPaths.rel('ergoptia.windows').replaceAll('/', '\\')}\\tests\\`;
const plan = [
	`core\t${root}unit\\a.ahk\tfirst - with a dash`,
	`core\t${root}unit\\a.ahk\tsecond`,
	`core\t${root}unit\\b.ahk\tthird`,
	`core\t${root}unit\\c.ahk\tfourth`
].join('\n');
const tap = [
	'1..4',
	'RUNNING 1/4 - first - with a dash',
	'ok 1 - first - with a dash',
	'# duration_ms 1 12.5',
	'RUNNING 2/4 - second',
	'not ok 2 - second — expected true [a.ahk:3]',
	'# duration_ms 2 1.000',
	'RUNNING 3/4 - third'
].join('\n');
const joined = batches.joinResults(plan, tap);
assert.deepEqual(
	joined.map((test) => [test.file, test.test, test.status, test.ms]),
	[
		['unit/a.ahk', 'first - with a dash', 'pass', 12.5],
		['unit/a.ahk', 'second', 'fail', 1],
		['unit/b.ahk', 'third', 'unfinished', null],
		['unit/c.ahk', 'fourth', 'unfinished', null]
	]
);
assert.equal(joined[1].detail, '— expected true [a.ahk:3]');
assert.equal(
	batches.joinResults(
		`core\t${root}unit\\a.ahk\tnative`,
		'ok 1 - native # SKIP NOT EXECUTED: no device'
	)[0].status,
	'skip',
	'a case the host could not run is not a pass'
);

const batch = ['unit/a.ahk', 'unit/b.ahk', 'unit/c.ahk'];
const crash = { tests: joined, empty: false, status: 5, stopped: null, output: 'boom' };
const sorted = batches.sortBatch(batch, crash);
assert.deepEqual(
	sorted.lost,
	['unit/b.ahk', 'unit/c.ahk'],
	'a crash loses the unfinished files only'
);
assert.equal(sorted.culprit, 'unit/b.ahk', 'the test that was running ended the process');
assert.equal(sorted.complete.length, 2);
assert.match(sorted.reason, /exited 5 .*boom/s);
const silent = { tests: [], empty: false, status: 3, stopped: null, output: '' };
assert.deepEqual(batches.sortBatch(batch, silent).lost, batch, 'a run without a plan ran nothing');
assert.deepEqual(
	batches.sortBatch(batch, { ...silent, empty: true }).lost,
	[],
	'files that register no test are complete'
);
const aborted = batches.abortedFile('unit/b.ahk', joined, 'boom');
assert.deepEqual(
	aborted.results.map((test) => `${test.test}: ${test.status}`),
	['first - with a dash: pass', 'second: fail', 'third: abort'],
	'only the test that was running answers for the end of the process'
);
assert.equal(aborted.results[2].detail, 'boom');
assert.deepEqual(
	aborted.unreached.map((test) => test.test),
	['fourth'],
	'a test that never started runs again without it, whatever the order'
);
const endToEnd = batches.abortedFile(batches.E2E_RUNNER, joined.slice(2), 'boom');
assert.deepEqual(endToEnd.unreached, [], 'the end-to-end runner cannot leave a test out');
assert.match(endToEnd.results[1].detail, /« third » ended the process/);
const mute = batches.abortedFile('unit/x.ahk', [], 'boom');
assert.equal(mute.results.length, 1, 'a silent crash is still one red');
assert.deepEqual(mute.unreached, []);

// ==================================================
// ==================================================
// ======= 2/ Judging against the ledger ============
// ==================================================
// ==================================================

const sample = {
	wine: 'wine-9.0',
	causes: { powershell: { why: 'x' }, timing: { why: 'x', unstable: true } },
	tests: { 'unit/a.ahk': { listed: 'powershell', shaky: 'timing', renamed: 'powershell' } }
};
const result = (test, status) => ({ file: 'unit/a.ahk', test, status, detail: '' });
const names = (tests) => tests.map((test) => test.test);
let judged = ledger.judge(
	[
		result('listed', 'fail'),
		result('shaky', 'pass'),
		result('renamed', 'abort'),
		result('new', 'fail')
	],
	sample,
	'wine-9.0 (Ubuntu)'
);
assert.deepEqual(names(judged.unlisted), ['new'], 'a red outside the ledger is a red');
assert.deepEqual(names(judged.listed), ['listed', 'renamed']);
assert.deepEqual(names(judged.stale), [], 'an unstable cause proves nothing by passing once');
// The cause of a listed red is Wine's; what the test leaves to the next one is not.
judged = ledger.judge(
	[{ ...result('listed', 'fail'), detail: `— no PowerShell — ${ledger.RESIDUE} (timer 7)` }],
	sample,
	'wine-9.0 (Ubuntu)'
);
assert.deepEqual(names(judged.unlisted), ['listed'], 'the list never hides a residue');
const framework = fs.readFileSync(
	path.join(repoPaths.abs('ergoptia.windows'), 'tests', 'test_framework.ahk'),
	'utf8'
);
assert.ok(framework.includes(ledger.RESIDUE), 'the runner knows the words of the framework');
const passing = [result('listed', 'pass'), result('shaky', 'fail')];
judged = ledger.judge(passing, sample, 'wine-9.0 (Ubuntu)');
assert.deepEqual(
	names(judged.stale),
	['listed', 'renamed'],
	'a listed test that passes, or no longer exists, must leave the ledger'
);

assert.deepEqual(
	ledger.judge(passing, sample, 'wine-11.0').stale,
	[],
	'another Wine may pass more, so it proves no entry stale'
);

const report = (unlisted, stale = [], loadFailures = []) => ({ unlisted, stale, loadFailures });
const red = result('new', 'fail');
const other = result('other', 'fail');
const never = () => assert.fail('must not run');
let verdict = ledger.classifyRed(report([red, other]), {
	retry: () => report([red, other]),
	baseline: () => report([other])
});
assert.deepEqual(
	verdict.blocking,
	['unit/a.ahk - new'],
	'an old red of the file excuses no new one'
);
assert.deepEqual(verdict.preExisting, ['unit/a.ahk - other']);
verdict = ledger.classifyRed(report([red]), { retry: () => report([]), baseline: never });
assert.deepEqual([verdict.blocking, verdict.passedAlone], [[], ['unit/a.ahk - new']]);
verdict = ledger.classifyRed(report([red]), { retry: () => null, baseline: () => null });
assert.equal(verdict.blocking.length, 1, 'a base that cannot answer excuses nothing');
verdict = ledger.classifyRed(report([], [red]), {
	retry: () => report([], [red]),
	baseline: never
});
assert.match(verdict.blocking[0], /remove it from the ledger/);
const broken = [{ file: 'tests/run_all.ahk', output: 'x' }];
verdict = ledger.classifyRed(report([], [], broken), { retry: never, baseline: () => report([]) });
assert.deepEqual(verdict.blocking, ['tests/run_all.ahk does not load or start']);
verdict = ledger.classifyRed(report([], [], broken), {
	retry: never,
	baseline: () => report([], [], broken)
});
assert.deepEqual([verdict.blocking, verdict.preExisting.length], [[], 1]);

// ==================================================
// ==================================================
// ======= 3/ The tracked ledger ====================
// ==================================================
// ==================================================

const tracked = ledger.read();
const driver = repoPaths.abs('ergoptia.windows');
const files = suite.allFiles(driver);
// Test files include other test files: a reader of run_all.ahk alone missed 233.
const onDisk = ['meta', 'unit'].flatMap((folder) =>
	filesUnder(path.join(driver, 'tests', folder))
		.map((file) => runnerPath(path.relative(repoPaths.REPO_ROOT, file).split(path.sep).join('/')))
		.map((name) => path.posix.relative(repoPaths.rel('ergoptia.windows', 'tests'), name))
		.filter((name) => /\/test_[^/]+\.ahk$/.test(name))
);
assert.ok(onDisk.length > 1000, `only ${onDisk.length} test files on disk; the reader broke`);
assert.deepEqual(
	onDisk.filter((name) => !files.includes(name)),
	[],
	'--all must run every test file'
);
const known = new Set([...files, batches.E2E_RUNNER]);
const used = new Set();
let entries = 0;
for (const [file, tests] of Object.entries(tracked.tests)) {
	assert.ok(known.has(file), `the ledger names ${file}, which no runner runs`);
	for (const [test, cause] of Object.entries(tests)) {
		assert.ok(tracked.causes[cause], `${file} - ${test}: unknown cause ${cause}`);
		used.add(cause);
		entries += 1;
	}
}
for (const [cause, { why }] of Object.entries(tracked.causes)) {
	assert.ok(typeof why === 'string' && why.length > 0, `the cause ${cause} says no reason`);
	assert.ok(used.has(cause), `no test has the cause ${cause}: remove it`);
}
assert.equal(
	entries,
	LEDGER_CEILING,
	entries > LEDGER_CEILING
		? 'the Wine ledger grew: fix the test or the driver instead of listing it'
		: 'the Wine ledger shrank: lower LEDGER_CEILING to keep the gain'
);

// ==================================================
// ==================================================
// ======= 4/ The gate on a Linux host ==============
// ==================================================
// ==================================================

const source = path.join(__dirname, 'lib', 'wine-gate.cjs');
/** Loads the gate as a Linux host with, or without, Wine. */
function gateOn(unavailable, calls = []) {
	const real = createRequire(source);
	const stubs = {
		'./wine-host.cjs': { ...wine, unavailable: () => unavailable },
		'node:child_process': {
			spawnSync(command, args) {
				const file = args.find((argument) => argument.startsWith('--files='));
				calls.push({ args, files: file && fs.readFileSync(file.slice(8), 'utf8') });
				const out = args.find((argument) => argument.startsWith('--report='));
				fs.writeFileSync(out.slice(9), JSON.stringify(report([])));
				return { status: 0 };
			}
		}
	};
	const context = vm.createContext({
		module: { exports: {} },
		__dirname: path.dirname(source),
		process: { execPath: 'node' },
		console,
		require: (name) => stubs[name] || real(name)
	});
	vm.runInContext(fs.readFileSync(source, 'utf8'), context, { filename: source });
	return context.module.exports;
}
// Ubuntu 26.04 keeps wineserver out of PATH: the CI's first load check failed on it.
const wineFolder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-wineserver-'));
const hostPath = process.env.PATH;
try {
	const server = path.join(wineFolder, 'wineserver');
	process.env.PATH = path.join(wineFolder, 'empty');
	assert.throws(() => wine.wineServer(server), /no wineserver on PATH or at/);
	fs.writeFileSync(server, '');
	assert.equal(wine.wineServer(server), server, "Wine's own folder is read when PATH has none");
	process.env.PATH = wineFolder;
	assert.equal(wine.wineServer('/absent'), server, 'PATH comes first');
} finally {
	process.env.PATH = hostPath;
	fs.rmSync(wineFolder, { recursive: true, force: true });
}

// The budget cuts from the end: a probe that quotes a changed function's name and a test
// that still calls a removed method run before it (2026-12-25 and 26, reds pushed).
const Nearest = require('./lib/nearest-ahk-tests.cjs');
const changeNames = Nearest.changedNames(
	[
		'--- a/x.ahk',
		'+++ b/x.ahk',
		'@@ -5,0 +6 @@ FeedReset(Args*) {',
		'+	LongerForget()',
		'+	if(Ready) {',
		'+	Settle(Key, () => 1)',
		'@@ -9 +10,2 @@ global State := 0',
		'+LongerForget() {',
		'-Former(Key) {',
		'-Moved(Key) {',
		'@@ -20,3 +20,0 @@ class Memory extends Store {',
		'-	Order(Key, Layers := Sort()) {',
		'-	static Size() => 3',
		'-	Get(Key) {',
		'@@ -40 +41 @@',
		'+Moved(Key, Other) {',
		'+	Learned(Key) { ; the source'
	].join('\n')
);
assert.deepEqual(changeNames, {
	changed: {
		bare: new Set(['feedreset', 'memory', 'former', 'moved', 'longerforget']),
		methods: new Set(['order', 'size', 'learned'])
	},
	removed: { bare: new Set(['former']), methods: new Set(['order', 'size']) }
});
const bodies = {
	'other.ahk': 'Called(), Kept.Get("k"), Order := 1, "Order of the day"',
	'call.ahk': 'FeedReset()',
	'text.ahk': 'for Name in ["Other", "FeedReset"]',
	'value.ahk': 'Kept.Learned("k")',
	'class.ahk': 'Kept := MEMORY()',
	'member.ahk': 'Kept.FeedReset()',
	'changed.ahk': '',
	'removed.ahk': 'former("k")',
	'meta/far.ahk': 'Called()',
	'meta/removed.ahk': 'Join(Kept.Order("k"))',
	'meta/text.ahk': 'HasMethod(Kept, "Order")'
};
const isMeta = (file) => file.startsWith('meta/');
const testNames = Object.keys(bodies);
assert.deepEqual(
	Nearest.nearestFirst(
		testNames.filter((file) => !isMeta(file)),
		testNames.filter(isMeta),
		{ changed: new Set(['changed.ahk']), names: changeNames, read: (file) => bodies[file] }
	),
	[
		...['removed.ahk', 'meta/removed.ahk', 'meta/text.ahk', 'changed.ahk'],
		...['call.ahk', 'text.ahk', 'value.ahk', 'class.ahk', 'other.ahk', 'member.ahk']
	],
	'callers of a removed name, the changed test, those that name the change, then the others'
);
const { provenUnits } = require('./lib/gate-evidence.cjs');
const ran = (notRun) => ({ status: 0, wine: { ...report([]), notRun } });
assert.deepEqual(provenUnits('ahk-suite', { files: ['a.ahk'] }, ran([])), ['a.ahk']);
assert.deepEqual(
	provenUnits('ahk-suite', { files: ['a.ahk'] }, ran(['meta/b.ahk'])),
	[],
	'a run the budget cut short is not reused as a pass'
);
assert.deepEqual(
	['TMPDIR', 'HTTPS_PROXY', 'no_proxy', 'CI', 'GITHUB_ACTIONS', 'PATH', 'HOME'].filter(
		wine.reachesWindows
	),
	['PATH', 'HOME'],
	'neither the temporary folder of the host, its proxy nor its CI reaches a desktop'
);
const { GATE_COMMANDS } = require('./verify-change.cjs');
const modes = { 'ahk-suite': 'suite', 'ahk-parse': 'load-check', 'ahk-e2e': 'e2e' };
const without = gateOn(`Wine is not installed; install it with: ${wine.INSTALL_COMMAND}`);
for (const [gate, mode] of Object.entries(modes)) {
	assert.equal(GATE_COMMANDS[gate].wine, mode, `verify-change runs ${gate} under Wine`);
	assert.ok(
		without.run(gate, mode, undefined, root).skipped.includes(wine.INSTALL_COMMAND),
		`${gate} without Wine is deferred, never passed, and names the install command`
	);
}
const calls = [];
const withWine = gateOn(null, calls);
withWine.run(
	'ahk-suite',
	'suite',
	[`${repoPaths.rel('ergoptia.windows')}/tests/unit/core/a.ahk`],
	root
);
assert.equal(calls[0].files, 'unit/core/a.ahk\n');
assert.ok(calls[0].args.includes('--with-meta'), 'the meta tests watch every AutoHotkey change');
withWine.run('ahk-suite', 'suite', [], root);
assert.equal(
	calls[1].files,
	'',
	'a change no test names still gets the load check and the meta tests'
);
withWine.run('ahk-parse', 'load-check', undefined, root);
assert.ok(calls[2].args.includes('--load-check'));
withWine.run('ahk-e2e', 'e2e', undefined, root);
assert.ok(calls[3].args.includes('--e2e'));
for (const { args } of calls)
	assert.ok(args.includes(`--driver=${path.join(root, repoPaths.rel('ergoptia.windows'))}`));
// A base whose driver sat in another folder once ran from a folder it did not have:
// Wine did not start, and a test already red there counted as introduced.
const oldBase = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-wine-base-'));
try {
	const oldDriver = path.join(oldBase, 'zz_old', 'windows');
	const oldTests = path.join(oldDriver, 'tests');
	fs.mkdirSync(oldTests, { recursive: true });
	fs.writeFileSync(path.join(oldTests, 'a.ahk'), '');
	for (const [mode, files] of [
		['suite', ['a.ahk']],
		['load-check', []],
		['e2e', []]
	]) {
		withWine.baseReport('ahk-suite', mode, files, oldBase, oldTests);
		assert.ok(calls.at(-1).args.includes(`--driver=${oldDriver}`), `${mode} on the base`);
	}
} finally {
	fs.rmSync(oldBase, { recursive: true, force: true });
}

// ==================================================
// ==================================================
// ======= 5/ The completed kernel32 ================
// ==================================================
// ==================================================

/** Writes 32-bit values at offsets from a base. */
function write32(image, base, values) {
	for (const [offset, value] of Object.entries(values))
		image.writeUInt32LE(value, base + Number(offset));
}

/** A 64-bit DLL of one section that exports `Code` (an address) and `Moved` (a forward). */
function smallDll() {
	const [pe, optional, raw] = [0x80, 0x98, 0x200];
	const image = Buffer.alloc(0x400);
	image.write('Wine builtin DLL', 0x40, 'latin1');
	image.write('PE\0\0', pe, 'latin1');
	image.writeUInt16LE(1, pe + 6);
	image.writeUInt16LE(0xf0, pe + 20);
	image.writeUInt16LE(0x20b, optional);
	write32(image, 0, { 0x3c: pe });
	write32(image, optional, { 32: 0x1000, 36: 0x200, 56: 0x2000, 60: raw, 112: 0x1000, 116: 0x100 });
	write32(image, optional + 0xf0, { 8: 0x200, 12: 0x1000, 16: 0x200, 20: raw });
	write32(image, raw, { 12: 0x1040, 16: 1, 20: 2, 24: 2, 28: 0x1028, 32: 0x1030, 36: 0x1038 });
	write32(image, raw, { 0x28: 0x1180, 0x2c: 0x1060, 0x30: 0x1050, 0x34: 0x1058 });
	image.writeUInt16LE(1, raw + 0x3a);
	const texts = { 0x40: 'small.dll', 0x50: 'Code', 0x58: 'Moved', 0x60: 'other.Moved' };
	for (const [offset, text] of Object.entries(texts))
		image.write(text, raw + Number(offset), 'latin1');
	return image;
}
const small = smallDll();
assert.deepEqual(Object.fromEntries(readExports(small)), { Code: 0x1180, Moved: 'other.Moved' });
const forwarded = addExportForwards(small, { Added: 'other.Real', Code: 'other.Ignored' });
assert.deepEqual(
	Object.fromEntries(readExports(forwarded)),
	{ Added: 'other.Real', Code: 0x1180, Moved: 'other.Moved' },
	'a missing name is forwarded; the code address and the old forward are kept'
);
assert.deepEqual(forwarded.subarray(0x200, 0x400), small.subarray(0x200), 'the code did not move');
assert.equal(addExportForwards(forwarded, { Added: 'x.y' }), forwarded, 'a complete DLL is kept');
assert.throws(() => addExportForwards(Buffer.alloc(0x400), {}), /64-bit PE/);
const dllFolder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-kernel32-'));
try {
	const dll = path.join(dllFolder, 'kernel32.dll');
	fs.writeFileSync(dll, small);
	completeKernel32(dll);
	const completed = fs.readFileSync(dll);
	for (const [name, target] of Object.entries(FORWARDS))
		assert.equal(readExports(completed).get(name), target);
	assert.ok(!completed.includes('Wine builtin DLL'), 'Wine would load its own copy instead');
	completeKernel32(dll);
	assert.deepEqual(fs.readFileSync(dll), completed, 'a second completion changes nothing');
	fs.writeFileSync(dll, small.fill(0, 0x40, 0x60));
	assert.throws(() => completeKernel32(dll), /not Wine's own kernel32/);
} finally {
	fs.rmSync(dllFolder, { recursive: true, force: true });
}

// The Windows tests start node.exe as the CI does: with the repository's version.
const { windows_node: windowsNode } = require('../dev/cloud-host-pins.json');
assert.equal(windowsNode.version, pinnedNodeVersion(), 'windows_node must follow .node-version');
assert.ok(windowsNode.url.includes(`/v${windowsNode.version}/`), 'the address is of that version');

// The start of the driver: only what Wine lacks is forgiven, and each end is named.
const ended = { status: 0, stopped: null, output: '' };
const logged = (text) => `2026-12-24 14:38:42:922 [ERROR] ${text}`;
const wineOnly = logged(
	'[TrayMenuStyle] uxtheme exports no ordinal 135 or 136; the menus stay light.'
);
assert.equal(bootProblem(ended, true, `${wineOnly}\n[INFO] [Boot] ready`), null);
assert.deepEqual(foreignErrors([wineOnly, logged('[TrayMenuStyle] other')].join('\n')), [
	logged('[TrayMenuStyle] other')
]);
assert.match(bootProblem(ended, true, logged('[Menu] broken')), /1 error\(s\):\n.*\[Menu\] broken/);
assert.match(bootProblem(ended, false, 'last line'), /without its ready receipt:\nlast line/);
const crashed = { ...ended, status: 3, output: 'This global variable has not been assigned' };
assert.match(bootProblem(crashed, false, ''), /exited 3\.\nThis global variable/);
assert.match(bootProblem({ ...ended, stopped: 'stall' }, false, 'last line'), /window:\nlast line/);

/**
 * A stopped batch leaves the private runner of its test in the checkout: it once stayed
 * there until someone deleted it. A stand-in for Wine leaves one, as a killed test does.
 */
async function checkLeftRunners() {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-left-runners-'));
	const tests = path.join(folder, 'tests');
	const inTests = () => fs.readdirSync(tests).sort();
	const put = (names) => names.forEach((name) => fs.writeFileSync(path.join(tests, name), ''));
	const { PATH } = process.env;
	try {
		fs.mkdirSync(tests);
		const left = '.ergopti_native_retirement_child_';
		fs.writeFileSync(
			path.join(folder, 'wine'),
			`#!/bin/sh\n: > "${left}\${ERGOPTI_TEST_RUN_OWNER}_1_2_3.ahk"\n`,
			{ mode: 0o755 }
		);
		// No process has the id 0; the parent of this one lives.
		const others = [
			`${left}wine${process.ppid}-0_1_2_3.ahk`,
			`.ergopti_start_custody_child_wine${process.pid}-1_1_2_3.ahk`,
			'.ergopti_startup_wine.ahk',
			'run_all.ahk'
		].sort();
		const dead = [`${left}12_34_56.ahk`, `${left}wine0-3_1_2_3.ahk`];
		put([...others, ...dead]);
		assert.deepEqual(removeLeftRunners(tests).sort(), dead.sort());
		assert.deepEqual(inTests(), others, 'a runner in use, or another file, stays');
		put(dead);
		const desktop = { index: 0, env: { PATH: `${folder}${path.delimiter}${PATH}` } };
		process.env.PATH = desktop.env.PATH;
		const session = { root: folder, ahk: 'AutoHotkey64.exe', stop() {} };
		await suite.runFiles(session, desktop, tests, ['unit/a.ahk'], null, 0);
		assert.deepEqual(inTests(), others, 'neither this batch nor a dead run leaves one');
	} finally {
		process.env.PATH = PATH;
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

checkLeftRunners().then(
	() =>
		console.log(
			`Wine suite: result reading, verdicts, ${entries} ledger entries, left runners and the gate passed.`
		),
	(error) => {
		console.error(error);
		process.exitCode = 1;
	}
);
