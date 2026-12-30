// tools/test/test-bench-ahk-startup-paths.cjs

/**
 * ==============================================================================
 * MODULE: Startup Benchmark Fixture Paths Tests
 * DESCRIPTION:
 * {tools}/dev/ahk/bench-ahk-startup.cjs boots the driver with LOCALAPPDATA set to a
 * private fixture. It wrote paths.toml at the fixture root and read the logs
 * from <fixture>\ergopti_plus\logs, the layout before the one-folder rename:
 * the driver then ignored the copied configuration and the benchmark failed on
 * a missing logs folder after a successful boot. Both paths now come from
 * app_dirs.toml, the declaration the driver and the startup smoke read.
 *
 * The first boot of a fresh private code copy rebuilds the hotstring and locale
 * caches that an installed driver reuses (about 1 s on the maintainer's PC), so
 * one warm-up boot runs by default and stays out of the summary.
 *
 * The private code copy links the trees the driver reads. The layout registry
 * moved inside the layouts tree, which is linked too: creating the registry's
 * parent folder first left a real folder where the layouts link goes, and
 * neither the benchmark nor the startup smoke could start (EEXIST).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { parse: parseToml } = require('smol-toml');
const AppDirs = require('./lib/app-dirs.cjs');
const {
	benchmarkFixturePaths,
	parseArgs,
	summarizeSamples
} = require('../dev/ahk/bench-ahk-startup.cjs');
const {
	createStartupCodeFixture,
	STARTUP_SCRATCH_REMOVAL
} = require('./lib/ahk-startup-fixture.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const Keystroke = require('../dev/ahk/bench-ahk-keystroke.cjs');
const Compare = require('../dev/ahk/bench-ahk-compare.cjs');
const Reload = require('../dev/ahk/bench-ahk-reload.cjs');
const Report = require('../dev/ahk/ahk-reload-report.cjs');
const Trace = require('../dev/ahk/ahk-reload-trace.cjs');
const { usedConfiguration } = require('../dev/lib/ahk-used-config.cjs');
const Profile = require('../dev/lib/ahk-boot-profile.cjs');
const { mergeIncludes } = require('../lib/drivers/ahk-include-merge.cjs');

const fixture = path.join('C:', 'private', 'fixture');
const { pathsFile, logDir } = benchmarkFixturePaths(fixture);

assert.equal(
	pathsFile,
	path.join(fixture, ...AppDirs.segments('config.windows', 'windows', 'paths_file')),
	'paths.toml is where the driver looks for it below %LOCALAPPDATA%'
);
assert.equal(
	logDir,
	path.join(fixture, ...AppDirs.segments('logs.windows', 'windows')),
	'the logs folder is the one the driver writes below %LOCALAPPDATA%'
);
assert.notEqual(path.dirname(pathsFile), fixture, 'paths.toml is inside the application folder');

// The set of Mac-only modifiers words one warning: two TOML files were read for it
// at every start. The loader reads it at the first question
// (tests/unit/keyboard/engine/tap_hold/test_shared_file.ahk asks one).
const tapHoldLoader = fs.readFileSync(
	repoPaths.abs('ergoptia.windows', 'tap_hold', 'engine', 'loader.ahk'),
	'utf8'
);
assert.match(tapHoldLoader, /^_TapHoldReadMacOnlyModifiers\(\) \{/m, 'the reader exists');
assert.doesNotMatch(
	tapHoldLoader,
	/^global .*_TapHoldReadMacOnlyModifiers\(/m,
	'no start reads the Mac-only modifiers'
);
console.log('[OK] startup benchmark fixture paths follow app_dirs.toml.');

// perf-bench-warm-caches-2026-11-17: the cold first boot of a private copy is
// not the boot an installed driver makes; it is a warm-up, not a sample.
assert.equal(parseArgs(['--config-dir=x']).warmup, 1, 'one warm-up boot by default');
assert.equal(parseArgs(['--config-dir=x', '--warmup=0']).warmup, 0, 'a cold boot stays measurable');
assert.throws(() => parseArgs(['--config-dir=x', '--warmup=-1']), /--warmup/);
assert.throws(() => parseArgs(['--config-dir=x', '--warm']), /Usage/);
const summary = summarizeSamples([
	{ elapsed_ms: 20000, warmup: true },
	{ elapsed_ms: 9000, warmup: false },
	{ elapsed_ms: 11000, warmup: false },
	{ elapsed_ms: 10000, warmup: false }
]);
assert.deepEqual(
	summary,
	{ samples: 3, warmup: 1, median_ms: 10000, max_ms: 11000, min_ms: 9000 },
	'the warm-up boot is printed but never summarized'
);
assert.throws(() => summarizeSamples([{ elapsed_ms: 1, warmup: true }]), /No measured sample/);
console.log('[OK] startup benchmark warm-up boots stay out of the summary.');

// startup-fixture-nested-link-2026-12-22: every linked tree is reachable in the
// private copy, a tree nested in another linked tree included.
const container = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-startup-fixture-'));
try {
	const source = path.join(container, 'source', repoPaths.rel('ergoptia.windows'));
	fs.mkdirSync(source, { recursive: true });
	const trees = ['ergoptia.shared', 'layouts', 'layouts.registry', 'site_img'];
	for (const id of trees) {
		const tree = path.join(container, 'source', repoPaths.rel(id));
		fs.mkdirSync(tree, { recursive: true });
		fs.writeFileSync(path.join(tree, 'probe.txt'), id);
	}
	const code = createStartupCodeFixture(path.join(container, 'code'), source);
	for (const id of trees)
		assert.equal(
			fs.readFileSync(path.join(container, 'code', repoPaths.rel(id), 'probe.txt'), 'utf8'),
			id,
			`${id} is reachable at its repository path in the private copy`
		);
	code.close();
	for (const id of trees)
		assert.ok(
			fs.existsSync(path.join(container, 'source', repoPaths.rel(id), 'probe.txt')),
			`closing the private copy leaves the source ${id} untouched`
		);
} finally {
	fs.rmSync(container, STARTUP_SCRATCH_REMOVAL);
}
console.log('[OK] the private startup copy links every tree the driver reads.');

// The keystroke benchmark measures a driver with its features on: a switch the
// template renames would silently leave it measuring an idle one.
const template = fs.readFileSync(
	path.join(
		repoPaths.REPO_ROOT,
		repoPaths.rel('ergoptia.windows'),
		'_generated/config_template.toml'
	),
	'utf8'
);
const benched = parseToml(usedConfiguration(template));
assert.equal(benched.metrics.enabled, true, 'the metrics capture is on');
assert.ok(
	Object.values(benched.category_enabled).every((value) => value === true),
	'every feature category is on'
);
const families = Object.values(benched.hotstrings).filter(
	(group) => group && typeof group === 'object' && !Array.isArray(group)
);
const sections = families.flatMap((group) =>
	Object.values(group).filter(
		(section) => section && typeof section === 'object' && 'enabled' in section
	)
);
assert.ok(sections.length > 20, 'the template declares the hotstring sections');
assert.ok(
	sections.every((section) => section.enabled === true),
	'every hotstring section is on'
);
assert.notEqual(benched.llm.enabled, true, 'the AI stays off: it would start a model server');
assert.deepEqual(Keystroke.parseArgs([]), { rounds: 4, wine: false });
assert.deepEqual(Keystroke.parseArgs(['--rounds=2', '--wine']), { rounds: 2, wine: true });
assert.throws(() => Keystroke.parseArgs(['--rounds=0']), /--rounds/);
assert.throws(() => Keystroke.parseArgs(['--fast']), /Usage/);
assert.equal(Keystroke.interpreterPath('/tmp/a b/x', true), 'Z:\\tmp\\a b\\x');
console.log('[OK] the keystroke benchmark turns on what a keystroke crosses, and only that.');

// The parse benchmark's merged script holds what AutoHotkey would load: each file
// once, in place, from the folder its own includes selected.
const graph = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-include-merge-'));
try {
	const write = (name, text) => {
		fs.mkdirSync(path.dirname(path.join(graph, name)), { recursive: true });
		fs.writeFileSync(path.join(graph, name), text);
	};
	write(
		'main.ahk',
		'\uFEFFa := 1\n#Include lib/one.ahk ; why\n#Include lib/one.ahk\n#Include *i absent.ahk\n#Include lib\n#Include two.ahk\nz := ";"\n'
	);
	write('lib/one.ahk', '; note\n#Include %A_LineFile%\\..\\deep\\three.ahk\none := 1 ; kept\n');
	write('lib/two.ahk', '/*\nblock\n*/\n#Include %A_ScriptDir%/lib/deep/three.ahk\ntwo := 2\n');
	write('lib/deep/three.ahk', 'three := 3\n');
	const code = mergeIncludes(path.join(graph, 'main.ahk'), { strip: true });
	assert.equal(code.files, 4);
	assert.equal(code.text, '\uFEFFa := 1\nthree := 3\none := 1 ; kept\ntwo := 2\nz := ";"');
	assert.match(mergeIncludes(path.join(graph, 'main.ahk')).text, /; note\n[^]*block/);
	write('broken.ahk', '#Include nowhere.ahk\n');
	assert.throws(() => mergeIncludes(path.join(graph, 'broken.ahk')), /missing/);
} finally {
	fs.rmSync(graph, { recursive: true, force: true });
}
console.log('[OK] the merged script holds each included file once, in its place.');

// Two versions are compared from what their benchmarks print: the measured boots
// only, and never a figure one side lacks taken for a gain.
const boot = (warmup) =>
	JSON.stringify({
		warmup,
		timing: [
			'x [INFO] [BootProfile] Pre-logger initialization (including script parse + load): ~900 ms.',
			'x [INFO] [BootProfile] Prefix watcher started: +47 ms (total 250 ms).',
			'x [INFO] [BootProfile] Boot complete in 1300 ms (since process start).',
			"x [INFO] [BootProfile] Pre-logger phase 'Bundle extracted' resources: wall=2.500 ms, process_cpu=0.000 ms.",
			"x [INFO] [BootProfile] Boot stage 'metrics' step 'mouse': wall=0.500 ms, process_cpu=0.000 ms.",
			"x [INFO] [BootProfile] Boot stage 'metrics' resources: wall=7.250 ms, process_cpu=0.000 ms.",
			"x [INFO] [BootProfile] Boot stage 'menu row about' resources: wall=9.000 ms, process_cpu=0.000 ms."
		]
	});
const figures = Compare.readFigures(
	['noise', boot(true), boot(false), '{"callback":"whole_key","median_us":400,"p99_us":700}'].join(
		'\n'
	)
);
assert.deepEqual(figures, [
	['boot to first key ms', 1150],
	['boot to ready ms', 1300],
	['Bundle extracted ms', 2.5],
	['metrics, mouse ms', 0.5],
	['metrics ms', 7.25],
	['whole_key median us', 400],
	['whole_key p99 us', 700]
]);
assert.deepEqual(
	Compare.comparisonLines(
		new Map([['a', [100, 300, 200]]]),
		new Map([
			['a', [150, 150]],
			['b', [1]]
		])
	),
	['a: 200.0 -> 150.0 (-25 %, n=2)', 'b: 1.0 (not in the baseline)']
);
assert.equal(Compare.parseArgs(['x', '--rounds=2']).rounds, 2);
assert.throws(() => Compare.parseArgs([]), /Usage/);
assert.throws(() => Compare.parseArgs(['x', '--rounds=0']), /Usage/);
console.log('[OK] two versions are compared by the medians of their measured boots.');

// A profiled boot marks each braced function once, except the busy ones and those
// that make every variable global; a mark changes no other line.
const unmarked = [
	'Alone() {',
	'\treturn 1',
	'}',
	'class Owner {',
	'\tstatic Method(Value) {',
	'\t}',
	'\t__New() {',
	'\t}',
	'}',
	'Busy() {',
	'}',
	'Everywhere() {',
	'\tglobal',
	'}',
	'if (Ready) {',
	'}'
];
const marked = Profile.markSource(unmarked.join('\n'), new Set(['Busy'])).split('\n');
const marks = marked.filter((line) => line.startsWith(Profile.MARK));
assert.deepEqual(
	marks.map((line) => /"(.+)"/.exec(line)[1]),
	['Alone', 'Owner.Method']
);
assert.equal(marked.indexOf(marks[0]), 1, 'a mark opens its function');
assert.deepEqual(
	marked.filter((line) => !marks.includes(line)),
	unmarked
);
const copy = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-profile-'));
try {
	const files = ['driver.ahk', '.wrapper.ahk', path.join('vendor', 'library.ahk')].map((name) =>
		path.join(copy, name)
	);
	fs.mkdirSync(path.join(copy, 'vendor'));
	for (const file of files) fs.writeFileSync(file, 'Alone() {\n}\n');
	Profile.createProfile(copy).mark(new Set());
	assert.deepEqual(
		files.map((file) => fs.readFileSync(file, 'utf8').includes(Profile.MARK)),
		[true, false, false],
		'the wrapper that holds the marks is never marked: they would call themselves without end'
	);
} finally {
	fs.rmSync(copy, { recursive: true, force: true });
}
const profiled = [30, 10, 20].map((total) =>
	Profile.readProfile(`Slow\t${total}\t5\t2\nBusy\t1\t1\t9999\n`)
);
assert.deepEqual([...Profile.busyFunctions(profiled[0])], ['Busy']);
assert.deepEqual(Profile.costliest(profiled, 'total', 1), ['    20.0 ms      2 call(s)  Slow']);
assert.equal(
	parseArgs(['--profile']).configArg,
	undefined,
	'the used configuration is the default'
);
assert.equal(parseArgs(['--config-dir=x', '--profile']).menuLatency, true);
assert.throws(() => parseArgs(['--config-dir=x', '--profile', '--warmup=0']), /--profile/);
console.log('[OK] a profiled boot names its costliest functions and changes nothing else.');

// A reload is judged by the keys that came out: transformed (232) while a driver
// serves them, plain (113) or never otherwise.
const pressed = (ticks, code) => ticks.flatMap((tick) => [`p ${tick}`, `c ${tick + 1} ${code}`]);
assert.deepEqual(
	Report.readGaps(
		[
			...pressed([0, 10], 113), // before the first driver: no reload
			...pressed([20, 30], 232),
			'r 35',
			'p 40',
			'd 45',
			...pressed([50, 60], 113),
			...pressed([70, 80], 232),
			'r 85',
			'b 86',
			...pressed([95, 100], 232)
		].join('\n')
	),
	[
		{ unserved_ms: 40, raw: 2, lost: 1, unfocused: 0, asked: true },
		{ unserved_ms: 15, raw: 0, lost: 0, unfocused: 1, asked: false }
	]
);
const lostIn = (...lines) => Report.readGaps(lines.join('\n')).map((gap) => gap.lost);
// The letter on its way when the reload is asked comes during it, and p 40 never does.
assert.deepEqual(lostIn('p 30', 'r 35', 'c 36 113', 'p 40', 'p 50', 'c 51 113'), [1]);
assert.deepEqual(lostIn('p 30', 'r 35', 'c 36 113', 'p 50', 'c 51 113'), [0]);
assert.deepEqual(
	lostIn('r 1', 'p 2', 'p 3', 'c 4 113', 'p 5', 'r 6', 'c 7 113', 'p 8', 'c 9 113'),
	[1, 0],
	'a press on its way is not the next reload that finds it back'
);
assert.equal(
	Report.describeReload('p 0\nc 1 113\nr 10\np 11\nc 12 232\np 20\nc 90 113\nc 91 232\n', 0),
	'p1 C2 p10 c80 C81',
	'one press that gave two characters is read from the times'
);
assert.deepEqual(
	Report.slowestPress(
		'p 0\nc 1 113\nr 1000 2026-12-23T10:00:00.500Z\np 1010\nc 1020 113\np 1100\nc 1500 232\n',
		'2026-12-23 10:00:00:500 [INFO] before\n2026-12-23 10:00:00:800 [INFO] meanwhile\n  more\n',
		0
	),
	{ wait_ms: 400, at_ms: 100, lines: ['2026-12-23 10:00:00:800 [INFO] meanwhile'] },
	'a slow press is read beside what the driver logged'
);
assert.deepEqual(
	Report.reloadSteps(
		[
			'2026-12-23 09:59:59:000 [INFO] earlier',
			'2026-12-23 10:00:00:000 [INFO] [Lifecycle] Reload requested by A.',
			'2026-12-23 10:00:00:090 [INFO] a quick step',
			'2026-12-23 10:00:00:100 [INFO] launch',
			'2026-12-23 10:00:03:000 [INFO] launched',
			'2026-12-23 10:00:03:010 [INFO] [Lifecycle] Keys served again 3010 ms after.',
			'2026-12-23 10:00:01:500 [INFO] the next driver, whose log opened late',
			'2026-12-23 10:00:09:000 [INFO] later'
		].join('\n')
	).map((steps) => steps.map((line) => line.slice(17, 23))),
	[['00:000', '00:100', '01:500', '03:000', '03:010']],
	'a slow reload is read in the order of time, whoever wrote each line'
);
assert.deepEqual(
	Report.beforeStalls(
		[
			'2026-12-23 10:00:00:000 [INFO] long before',
			'2026-12-23 10:00:01:500 [INFO] what held it',
			'2026-12-23 10:00:02:000 [ERROR] [HotPath] Keyboard hook stall: held.',
			'2026-12-23 10:00:02:001 [INFO] after'
		].join('\n')
	),
	[
		[
			'2026-12-23 10:00:01:500 [INFO] what held it',
			'2026-12-23 10:00:02:000 [ERROR] [HotPath] Keyboard hook stall: held.'
		]
	],
	'a stall is read beside what was logged before its alarm'
);
const at = (ms, text) => `2026-12-22 10:00:0${ms} [INFO] [Lifecycle] ${text}`;
assert.deepEqual(
	Report.readPhases(
		[
			at('0:000', 'Exit requested: reason=Reload code=0 by=a reload.'),
			at('1:000', 'Exit requested: reason=Reload code=0 by=a reload.'),
			at(
				'2:500',
				"Keys served again 3000 ms after the reload's launch, 900 ms after the previous driver ended."
			),
			at('9:000', 'Exit requested: reason=Exit code=0 by=the user.')
		].join('\n')
	),
	[{ exit_ms: 600, boot_ms: 900 }],
	'the last request is the one that ended the driver'
);
// The second press is the lost one: the third came out late, and the last with it.
const WITH_A_LOSS = 'p 10\nc 12 113\np 130\np 250\nc 260 113\np 370\nc 371 113\n';
assert.deepEqual(Trace.lostPresses(WITH_A_LOSS), [130]);
assert.deepEqual(Trace.lostPresses('p 10\np 20\nc 25 113\nc 26 113\n'), [], 'a wait loses nothing');
// The 10th press gives nothing and the 40th two characters: a count reads no loss.
const HIDDEN_LOSS = Array.from({ length: 60 }, (_, index) => {
	const character = `c ${index * 120 + 5} 113\n`;
	return `p ${index * 120}\n${character.repeat({ 10: 0, 40: 2 }[index] ?? 1)}`;
}).join('');
assert.deepEqual(Trace.lostPresses(HIDDEN_LOSS), [1200], 'a doubled character hides no loss');
assert.deepEqual(Trace.describeLosses(WITH_A_LOSS, '100 7 hooks go\n900 7 hooks go\n'), [
	[
		'-120 ms  typist p',
		'-118 ms  typist c 113',
		'-30 ms  driver 7 hooks go',
		'0 ms  typist p',
		'120 ms  typist p',
		'130 ms  typist c 113',
		'240 ms  typist p',
		'241 ms  typist c 113',
		// The driver's next line, past the window: it says how long it held the key.
		'770 ms  driver 7 hooks go'
	].join('\n')
]);
// Two drivers trace at once during a reload: a file they share refuses one, which ended its start.
assert.match(
	Trace.traceFunctions(),
	/FileOpen\(EnvGet\("ERGOPTI_RELOAD_BENCH_LEDGER"\) \. "\.keys" \. ProcessExist\(\), "a"\)/,
	'each driver traces in a file of its own'
);
assert.doesNotMatch(
	Trace.traceFunctions(),
	/FileAppend/,
	'a trace opens no file beside a key: it would hold the key it is there to explain'
);
const traces = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-reload-traces-'));
try {
	const ledger = path.join(traces, 'ledger');
	assert.equal(Trace.readTrace(ledger), '', 'a run without a trace has none');
	fs.writeFileSync(ledger, 'rr');
	fs.writeFileSync(`${ledger}.keys12`, '300 12 key taken\n');
	fs.writeFileSync(`${ledger}.keys7`, '100 7 hooks go\n');
	assert.deepEqual(
		Trace.readTrace(ledger).trim().split('\n').sort(),
		['100 7 hooks go', '300 12 key taken'],
		'the trace of every driver is read'
	);
} finally {
	fs.rmSync(traces, { recursive: true, force: true });
}
const ASKED = '2026-12-23 10:00:00:000 [INFO] [Lifecycle] Reload requested by _ReloadBenchTick.';
const FOREIGN = '2026-12-23 10:00:09:000 [INFO] [Lifecycle] Reload requested by LayoutPoll.';
const BEFORE_FOREIGN = '2026-12-23 10:00:08:500 [INFO] [Layout] the layout changed';
assert.deepEqual(
	Report.unexpectedReloads([ASKED, BEFORE_FOREIGN, FOREIGN].join('\n')),
	[BEFORE_FOREIGN, FOREIGN],
	'a reload the bench did not ask for is named, with what came before it'
);
assert.deepEqual(
	Report.unexpectedReloads(ASKED),
	[ASKED],
	'nothing foreign: the requests themselves'
);
assert.deepEqual(Reload.parseArgs(['--reloads=2', '--every=120']), {
	reloads: 2,
	every: 120,
	prepared: false,
	compiled: false,
	slowKeys: false,
	trace: false,
	noLoss: false,
	wine: false
});
assert.equal(Reload.parseArgs(['--prepared']).prepared, true);
assert.equal(Reload.parseArgs(['--trace']).trace, true);
assert.equal(Reload.parseArgs(['--slow-keys']).slowKeys, true);
assert.equal(Reload.parseArgs(['--no-loss']).noLoss, true);
assert(Report.servesAtTheEnd('c 1 113\nc 2 232\nc 3 113\n'), 'served up to its own end');
assert(!Report.servesAtTheEnd('c 1 113\nc 2 232\n' + 'c 3 113\n'.repeat(9)), 'held for good');
for (const wrong of [['--reloads=0'], ['--every=5000'], ['x']])
	assert.throws(() => Reload.parseArgs(wrong), /Usage/);
console.log('[OK] a reload is measured by the keys that came out, and split by the log.');
