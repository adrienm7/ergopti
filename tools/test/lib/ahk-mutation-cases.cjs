// tools/test/lib/ahk-mutation-cases.cjs

/**
 * ==============================================================================
 * MODULE: AutoHotkey Mutation Lane Cases
 * DESCRIPTION:
 * What test-driver-mutation.cjs requires of the AutoHotkey lane: the functions
 * it sees, what it reports of the tests, what it weaves and what it compiles.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const {
	childFile,
	childInclude,
	forgetChildren,
	tellChildren
} = require('../../mutation/ahk-child.cjs');
const {
	BatchJudge,
	judging,
	openMutants,
	readSteps,
	refusedLine
} = require('../../mutation/ahk-batch.cjs');
const {
	Coverage,
	instrument,
	isEmpty,
	isOf,
	listDigest,
	readLogs,
	readReached,
	recording,
	share
} = require('../../mutation/ahk-coverage.cjs');
const { AhkLane, stagesOf, withoutTestList } = require('../../mutation/ahk-lane.cjs');
const { openRunner } = require('../../mutation/ahk-runner.cjs');
const { functionAt, listFunctions } = require('../../mutation/ahk-syntax.cjs');
const { TreeGuard } = require('../../mutation/ahk-tree.cjs');
const { listSlots, weave } = require('../../mutation/ahk-weave.cjs');
const { listMutants } = require('../../mutation/mutants.cjs');

const functions = [
	'\uFEFFglobal A := 1',
	'/** One line. */',
	'Plain(X := (1 + 2)) { ; comment',
	'\tif (X) {',
	'\t\treturn () => X',
	'\t}',
	'}',
	'Whole(',
	'\tX) {',
	'\tglobal',
	'\treturn X',
	'}',
	'class Box {',
	'\tstatic Make(X) => X',
	'\t\t. "z"',
	'\tSize {',
	'\t\tget => 4',
	'\t\tset {',
	'\t\t\tthis.S := value',
	'\t\t}',
	'\t}',
	'}',
	'Plain(3)'
].join('\n');

/** Every shape of function is seen, and a place belongs to the innermost one. */
function checkFunctions() {
	const listed = listFunctions(functions);
	assert.deepEqual(
		listed.map(({ name, arrow }) => `${name}${arrow ? ' =>' : ''}`),
		['Plain', 'Whole', 'Make =>', 'get =>', 'set']
	);
	const owner = (text) => functionAt(listed, functions.indexOf(text))?.name;
	assert.equal(owner('() => X'), 'Plain');
	assert.equal(owner('. "z"'), 'Make');
	assert.equal(owner('this.S'), 'set');
	assert.equal(owner('A := 1'), undefined);
	assert.equal(functionAt(listed, functions.lastIndexOf('Plain(3)')), null);
}

/** What a test, a loading file and a child script enter is told apart. */
function checkCoverage() {
	const listed = listFunctions(functions);
	const reporting = instrument(
		functions,
		listed,
		listed.map((_, index) => index + 1)
	);
	assert.match(
		reporting,
		/Plain\(X := \(1 \+ 2\)\) \{\nif IsSet\(MutationReached\)\nMutationReached\(1\)\n/
	);
	// AutoHotkey refuses a bare « global » that is not the first line of its function.
	assert.match(reporting, /\tglobal\nif IsSet\(MutationReached\)\nMutationReached\(2\)\n/);
	assert.match(
		reporting,
		/=> \(IsSet\(MutationReached\) \? MutationReached\(3\) : IsSet\(MutationChild1\) \? MutationChild1\.Reach\(3\) : 0, X\n\t\t\. "z"\)/
	);
	assert.match(
		reporting,
		/MutationReached\(5\)\nelse if IsSet\(MutationChild1\)\nMutationChild1\.Reach\(5\)\n/,
		'a child script has no receiver: it reports by itself'
	);
	assert.equal(reporting.match(/^class MutationChild1 \{$/gm).length, 1);
	assert.equal(instrument('A := 1', [], []), 'A := 1');
	assert.throws(() => recording('RunTests()'), /puts the state back/);
	assert.match(
		recording('#Include unit/a.ahk\nTEST_STATE_PUT_BACK := ProcessStatePutBack'),
		/MutationWrite\("loading"\)\n#Include unit\/a\.ahk\nMutationWrite\("unit\/a\.ahk"\)/,
		'what a test file enters as it loads is told apart from the driver around it'
	);
	assert.deepEqual(
		share(
			{ ids: [11, 12] },
			[{ reached: [12, 40] }, { reached: [40] }, { reached: [11] }],
			[40, 11]
		),
		{
			reached: [
				[0, [1]],
				[2, [0]]
			],
			loading: [0]
		},
		'the coverage kept of a source names its own functions only'
	);
	checkFailing();
	checkKeptCoverage();
	checkLogs();
	checkChildren();
}

/**
 * What a child script is told never passes by a call its fixture can answer itself:
 * one that answered EnvGet ran without any mutant, and seemed to enter nothing.
 */
function checkChildren() {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-mutation-child-'));
	try {
		const include = childInclude(root);
		const source = 'F() {\n\treturn 1\n}\n';
		const reporting = instrument(source, listFunctions(source), [1], include);
		const woven = weave(source, listMutants(source, 'ahk'), include);
		assert.ok(woven.woven.length > 0);
		for (const text of [reporting, woven.text]) {
			assert.ok(text.includes(`\n${include}\n`));
			assert.doesNotMatch(text, /EnvGet|ProcessExist/);
		}
		assert.match(reporting, /if Append\.IsBuiltIn/, 'a replaced writer is not called');
		tellChildren(root, 'Z:\\logs\\a`b.txt');
		assert.equal(
			fs.readFileSync(childFile(root), 'utf8'),
			'class MutationTold {\n\tstatic Mutant := 0, Log := "Z:\\logs\\a``b.txt"\n}\n'
		);
		forgetChildren(root);
		assert.ok(!fs.existsSync(childFile(root)), 'the source no longer includes it');
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

/** A test that already fails without any mutant is named: what it could kill, nothing does. */
function checkFailing() {
	const coverage = new Coverage({ suite: 'tests' });
	const ended = ['pass', 'fail', 'skip'].map((status) => ({
		file: 'unit/a.ahk',
		test: status,
		status,
		ms: 1
	}));
	const passed = coverage.settle(ended, { tests: new Map(), files: new Map() });
	assert.deepEqual(
		passed.map(({ test }) => test),
		['pass']
	);
	assert.deepEqual([...coverage.failing.get('tests/unit/a.ahk')], ['fail']);
}

/** Coverage kept from an earlier run counts only for the very tests it was measured with. */
function checkKeptCoverage() {
	const tests = [
		{ test: 'a', ms: 1 },
		{ test: 'b', ms: 2 }
	];
	const suite = (...tests) =>
		['#Include ../code.ahk', ...tests.map((test) => `#Include unit/${test}`), 'RunTests()\n'].join(
			'\n'
		);
	assert.equal(withoutTestList(suite('a.ahk', 'b.ahk')), withoutTestList(suite('a.ahk')));
	assert.equal(withoutTestList(suite('a.ahk')), '#Include ../code.ahk\nRunTests()\n');
	assert.ok(isEmpty(['a.ahk'], '1..0'), 'a file can only include the tests of others');
	assert.ok(
		!isEmpty(['a.ahk'], 'a.ahk (3) : ==> Missing operand.'),
		'one that does not load is no such file'
	);
	assert.ok(!isEmpty(['a.ahk', 'b.ahk'], '1..0'));
	const kept = { reached: [[1, [0]]], loading: [], of: listDigest(tests), hash: 'h' };
	const later = [
		{ test: 'a', ms: 5 },
		{ test: 'b', ms: 9 }
	];
	assert.ok(isOf(kept, later, 'h'), 'the time is no matter');
	assert.ok(!isOf(kept, tests.slice(0, 1), 'h'), 'fewer tests: the numbers name other ones');
	assert.ok(!isOf(kept, tests, 'changed'), 'a changed source they enter');
	assert.ok(isOf({ ...kept, reached: [] }, tests, 'changed'), 'one they never entered');
	assert.ok(isOf({ ...kept, reached: [], loading: [2] }, tests, 'changed'), 'one entered at load');
	assert.ok(!isOf(undefined, tests, 'h'));
}

/** What the runner and the child scripts of its tests wrote is read together. */
function checkLogs() {
	const logs = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-mutation-logs-'));
	try {
		assert.deepEqual(
			readLogs(logs, 'log.txt').outside,
			[],
			'a run that entered nothing wrote nothing'
		);
		fs.writeFileSync(path.join(logs, 'log.txt'), '1\t4\n');
		fs.writeFileSync(path.join(logs, 'log.txt.child.31'), '7\n9\n');
		fs.writeFileSync(path.join(logs, 'log.txt.child.32'), '7\n');
		const { reached: own, outside } = readLogs(logs, 'log.txt');
		assert.deepEqual([...own.tests], [[1, [4]]]);
		assert.deepEqual(outside.sort(), [7, 7, 9], 'every child script wrote its own log');
	} finally {
		fs.rmSync(logs, { recursive: true, force: true });
	}
	const reached = readReached('loading\t7\nunit/a.ahk\t3\n1\t4\n1\t5\n2\t4\n');
	assert.deepEqual(reached.loading, [7]);
	assert.deepEqual([...reached.files], [['unit/a.ahk', [3]]]);
	assert.deepEqual(
		[...reached.tests],
		[
			[1, [4, 5]],
			[2, [4]]
		]
	);
}

const body = [
	'global TOP := 1',
	'F(A, B := 2) {',
	'\tstatic Once := 3',
	'\tlocal C := A + 4',
	'\tC++ ; counted',
	'\tif A',
	'\t\t|| C {',
	'\t\treturn {k: 5}',
	'\t} else if (C = 6)',
	'\t\tG(C,',
	'\t\t\t7)',
	'\tloop parse, A, ","',
	'\t\tC := 8, G(9)',
	'\tfor K, V in A.List()',
	'\t\ttry G(K)',
	'\tcatch',
	'\t\tthrow Error("x")',
	'\tswitch A {',
	'\t\tcase 10: C := 11',
	'\t}',
	'\tH(X) => X + 12',
	'\treturn C, 13',
	'}'
].join('\n');
/** Only what runs each time its function does is woven, one line naming its mutants. */
function checkWeaving() {
	const slots = listSlots(body).map(
		({ kind, start, end }) => `${kind[0]} ${body.slice(start, end)}`
	);
	assert.deepEqual(
		slots,
		[
			'e A + 4',
			's C++',
			'e A\n\t\t|| C',
			'e {k: 5}',
			'e (C = 6)',
			's G(C,\n\t\t\t7)',
			's C := 8, G(9)',
			'e A.List()',
			's G(K)',
			'e Error("x")',
			'e A',
			's C := 11',
			'e X + 12'
		],
		'only what runs each time its function does is woven'
	);
	const picked = listMutants(body, 'ahk').filter(({ original }) =>
		/^(?:[2-9]|1[0-3])$/.test(original)
	);
	const cloth = weave(body, picked);
	const literals = (indexes) => indexes.map((index) => picked[index].original).join();
	assert.equal(literals(cloth.woven), '4,5,6,7,8,9,11,12');
	assert.equal(
		literals(cloth.apart),
		'2,3,10,13',
		'defaults, static values, cases and lists stand apart'
	);
	assert.ok(cloth.text.includes('local C :=  (MutationSwitch.On = 3 ? (A + 5\n)\n: (A + 4\n))'));
	assert.ok(
		cloth.text.includes(
			'if (MutationSwitch.On = 6) {\nG(C,\n\t\t\t8)\n}\nelse {\nG(C,\n\t\t\t7)\n}'
		)
	);
	checkOpenings(cloth.text);
	// AutoHotkey reads a line starting with « ( » as a continuation section.
	assert.doesNotMatch(cloth.text.replace(body, ''), /^\s*\(/m);
	cloth.text.split('\n').forEach((line, index) => {
		const number = /MutationSwitch\.On = (\d+)/.exec(line)?.[1];
		if (number)
			assert.ok(cloth.owners[index].includes(number - 1), `line ${index + 1} names its mutant`);
	});
	const cut = { ...picked[2], operator: 'arithmetic', original: '+', replacement: '/' };
	const spread = 'F(A) {\n\tG(A*)\n}\n';
	const star = { start: spread.indexOf('*'), end: spread.indexOf('*') + 1 };
	assert.deepEqual(weave(spread, [{ ...cut, ...star }]).apart, [0], 'a spread is no product');
}

/**
 * A block alone on its line after a call « Fn(A, B) » turns the call into the
 * definition of a function, which nobody runs: the tests then fail without any
 * mutant. The variants of a statement stand in a block no line can take for its own.
 */
function checkOpenings(woven) {
	assert.doesNotMatch(woven, /\n\{\n/);
	assert.equal(
		woven.match(/\nswitch 1 \{\ncase 1:\nif \(MutationSwitch\.On = /g).length,
		woven.match(/^else \{$/gm).length
	);
	const calls = 'F(A, B) {\n\tG(A, B)\n\tH(A, 1)\n}\n';
	const [change] = listMutants(calls, 'ahk').filter(({ original }) => original === '1');
	assert.ok(
		weave(calls, [change]).text.includes(
			'\tG(A, B)\n\t\nswitch 1 {\ncase 1:\nif (MutationSwitch.On = 1) {\nH(A, 2)\n}\nelse {\nH(A, 1)\n}\n}\n'
		)
	);
}

/** Which verdicts of a batch are kept, and how long one mutant may take. */
function checkBatches() {
	assert.deepEqual(
		readSteps('ready\nunusable\t2\n4\tstarted\n4\tkilled\n5\tstarted\n5\tsurvived\n6\tstarted\n'),
		{
			states: new Map([
				[4, 'killed'],
				[5, 'survived']
			]),
			stopped: 6,
			absent: false,
			unusable: [1]
		}
	);
	assert.equal(readSteps('7\tstarted\n7\tdamaged\n').stopped, 7, 'damaged memory settles nothing');
	assert.equal(refusedLine('Z:\\a.ahk (41) : ==> Missing operand.'), 41);
	assert.equal(refusedLine('ready'), null);
	const after = (result) =>
		openMutants(
			{ woven: [0, 1, 2, 3, 5], owners: [undefined, [1, 2, 3]] },
			{ states: new Map(), stopped: null, refusedLine: null, output: '', ...result }
		);
	assert.deepEqual(
		after({ states: new Map([[1, 'killed']]), stopped: 3 }),
		[[1, 3, 5]],
		'the mutant that ended the process is left out'
	);
	assert.deepEqual(after(readSteps('absent\n')), [], 'a file only a child script loads');
	assert.deepEqual(
		after({ refusedLine: 2 }),
		[[0, 5], [1, 2], [3]],
		'the refused line is searched'
	);
	assert.deepEqual(
		after({ refusedLine: 1 }),
		[[], [0, 1, 2], [3, 5]],
		'a refused line no mutant is known for condemns none of them'
	);
	assert.deepEqual(openMutants({ woven: [4], owners: [] }, { refusedLine: 1 }), [[]]);
	assert.match(judging('A()\nRunTests()\n'), /^A\(\)\nMutationJudge\(\)\n/);
	assert.throws(() => judging('A()'), /RunTests/);

	const shape = (tests) => stagesOf(tests).map((stage) => stage.map(({ test }) => test).join());
	const timed = (...times) => times.map((ms, index) => ({ test: `t${index}`, ms }));
	assert.deepEqual(shape(timed(900, 5, 400)), ['t1,t2', 't0'], 'the quickest tests judge first');
	assert.deepEqual(shape(timed(5000)), ['t0'], 'a slow test alone still judges');
	assert.deepEqual(
		shape(timed(10, 29000, 20000)),
		['t0', 't2', 't1'],
		'the slowest tests come last, and none is left out'
	);
	assert.deepEqual(shape([]), []);
}

/** A batch gives a mutant that lives every test entering its code before letting it go. */
async function checkRounds() {
	const source = 'F() {\n\treturn 1 + 2\n}\n';
	const mutants = listMutants(source, 'ahk')
		.slice(0, 3)
		.map((mutant) => ({ ...mutant, source, file: 'f.ahk' }));
	const tests = [
		{ file: 'quick.ahk', test: 'quick', ms: 10 },
		{ file: 'slow.ahk', test: 'slow', ms: 90000 }
	];
	const batches = new BatchJudge({
		roots: ['copy'],
		reaching: () => [tests, []],
		each: async (list, work) => {
			for (const item of list) await work(item, 0);
		}
	});
	const ran = [];
	batches.run = async (_worker, jobs, choose) => {
		const names = choose(jobs[0].mutant).map(({ test }) => test);
		ran.push(`${jobs.length}: ${names}`);
		const verdict = (job) =>
			job.mutant === mutants[0] && names.includes('slow') ? 'killed' : 'survived';
		return {
			states: new Map(jobs.map((job, index) => [index + 1, verdict(job)])),
			stopped: null,
			refusedLine: null,
			output: '',
			// The last one met a test that fails without any mutant.
			spared: new Set(names.includes('slow') ? [3] : [])
		};
	};
	const told = [];
	await batches.settle(
		mutants.map((mutant) => ({ mutant })),
		({ mutant }, state) => told.push(`${mutants.indexOf(mutant)} ${state}`),
		null
	);
	assert.deepEqual(ran, ['3: quick', '3: quick,slow']);
	assert.deepEqual(told, ['0 killed', '1 survived', '2 survived']);
	assert.deepEqual([...batches.met], [mutants[1]], 'one a failing test left out is judged again');
	const said = [];
	const { log } = console;
	console.log = (line) => said.push(line);
	try {
		const plan = [
			{ number: 4, tests: [0] },
			{ number: 5, tests: [0, 1] }
		];
		assert.deepEqual([...batches.spared([1], tests, plan, 'f.ahk')], [5]);
		batches.spared([1], tests, plan, 'f.ahk');
	} finally {
		console.log = log;
	}
	assert.equal(said.length, 1, 'a test failing without any mutant is named, once');
	assert.match(said[0], /f\.ahk: « slow » \(slow\.ahk\) fails without any mutant/);
}

/** A mutant judged alone survives only the tests that all judged it. */
async function checkAlone() {
	const test = (name, ms = 1) => ({ file: `${name}.ahk`, test: name, ms });
	const [near, slow, beside] = [test('near'), test('slow', 90000), test('beside')];
	const verdict = async ({ quick = false, met = false, fails = [], kills = null }) => {
		const lane = new AhkLane({ quick, suite: '' });
		const mutant = {
			file: 'f.ahk',
			source: 'A := 1',
			start: 5,
			end: 6,
			replacement: '2',
			paths: []
		};
		const stages = [];
		lane.reaching = () => [[near, slow], [beside]];
		lane.batches.reaching = lane.reaching;
		if (met) lane.batches.met.add(mutant);
		lane.tree = { write() {}, mend: () => [] };
		lane.tell = () => {};
		// A test named twice in fails also fails apart.
		lane.baseline = async (_worker, stage) => {
			const failing = (name) =>
				fails.filter((other) => other === name).length > (stage.length > 1 ? 0 : 1);
			return {
				names: new Set(stage.map(({ test: name }) => name).filter((name) => !failing(name)))
			};
		};
		lane.judgeStage = async (_worker, stage, { names }) => {
			stages.push([...names].join('+'));
			return names.has(kills) ? 'killed' : 'survived';
		};
		const { state, left } = await lane.judgeMutant(0, mutant, []);
		return `${state}${left ? ` ${left}` : ''}: ${stages}`;
	};
	assert.equal(await verdict({}), 'survived: near,slow,beside', 'every test runs');
	assert.equal(await verdict({ kills: 'slow' }), 'killed: near,slow', 'the slowest one can kill');
	assert.equal(await verdict({ quick: true }), 'not judged 1: near,slow');
	assert.equal(await verdict({ quick: true, met: true }), 'not judged 1: near');
	assert.equal(await verdict({ fails: ['slow', 'slow'] }), 'not judged 1: near,beside');
	const pair = new AhkLane({ quick: false, suite: '' });
	pair.reaching = () => [[near, beside], []];
	pair.tree = { write() {}, mend: () => [] };
	const runs = [];
	pair.baseline = async (_worker, stage) => ({
		names: new Set(stage.length > 1 ? ['near'] : stage.map(({ test: name }) => name))
	});
	pair.judgeStage = async (_worker, _stage, { names }) => (
		runs.push([...names].join('+')),
		'survived'
	);
	const alone = { file: 'f.ahk', source: 'A := 1', start: 5, end: 6, replacement: '2', paths: [] };
	assert.equal((await pair.judgeMutant(0, alone, [])).state, 'survived');
	assert.deepEqual(runs, ['near', 'beside'], 'one that fails beside another judges apart');
	pair.baseline = async (_worker, stage) => ({
		names: new Set(stage.length > 1 ? [] : stage.map(({ test: name }) => name))
	});
	assert.equal((await pair.judgeMutant(0, alone, [])).state, 'survived');
	assert.deepEqual(runs.slice(2), ['near', 'beside'], 'a group that fails whole is split');
}

/** The trimmed runner keeps what the wanted tests need. */
function checkRunner() {
	const suite = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-mutation-runner-'));
	try {
		const files = {
			'run_all.ahk': [
				'#Include ../code.ahk',
				'#Include unit/test_wanted.ahk',
				'#Include unit/test_dropped.ahk',
				'#Include unit/test_helper.ahk',
				'#Include unit/test_setup.ahk',
				'#Include unit/test_stub.ahk',
				'#Include unit/other_name.ahk',
				'#Include unit/helpers.ahk',
				'; Watchdog: kill the process if RunTests() never returns',
				'RunTests()'
			],
			'../code.ahk': ['global SPEED := 0', 'Load() {', '\treturn OnlyInTests()', '}'],
			'late.ahk': ['Late() => 1'],
			'unit/test_wanted.ahk': ['/** One line. */', 'Test("a", () => _Shared())'],
			'unit/test_dropped.ahk': ['#Include ../late.ahk', 'Test("b", () => _Shared())'],
			'unit/test_helper.ahk': [
				'/** One line. */',
				'_Shared() {',
				'\treturn "}"',
				'}',
				'Test("c", 0)'
			],
			'unit/test_setup.ahk': ['SPEED := 4'],
			'unit/test_stub.ahk': ['OnlyInTests() {', '}'],
			'unit/other_name.ahk': ['Test("e", 0)'],
			'unit/helpers.ahk': ['; Test("in a comment", 0)', 'Help() => A.Test(1)'],
			'unit/test_new.ahk': ['Test("d", 0)']
		};
		fs.mkdirSync(path.join(suite, 'tests', 'unit'), { recursive: true });
		for (const [file, lines] of Object.entries(files))
			fs.writeFileSync(path.join(suite, 'tests', file), lines.join('\n'));
		const runner = openRunner(path.join(suite, 'tests'), ['unit/test_new.ahk']);
		const kept = (...selected) =>
			[...runner.write(selected).matchAll(/^#Include (.*)$/gm)].map(([, file]) => file);
		const always = ['unit/test_setup.ahk', 'unit/test_stub.ahk'];
		assert.deepEqual(
			kept('unit/test_wanted.ahk'),
			['../code.ahk', 'unit/test_wanted.ahk', 'late.ahk', 'unit/test_helper.ahk', ...always],
			'a dropped file hands over its production code; helpers and load-time setups stay'
		);
		assert.deepEqual(
			runner.dependencies('unit/test_wanted.ahk'),
			['late.ahk', 'run_all.ahk', 'unit/test_helper.ahk', ...always, 'unit/test_wanted.ahk'],
			'a verdict depends on the helpers of its tests'
		);
		assert.deepEqual(
			kept('unit/test_new.ahk'),
			['../code.ahk', 'late.ahk', ...always, 'unit/test_new.ahk'],
			'a test file run_all.ahk does not include yet runs'
		);
		assert.deepEqual(
			[...runner.registering],
			['wanted', 'dropped', 'helper']
				.map((name) => `unit/test_${name}.ahk`)
				.concat('unit/other_name.ahk'),
			'a listed file that registers tests is one of them, whatever its name'
		);
	} finally {
		fs.rmSync(suite, { recursive: true, force: true });
	}
}

/** What a mutant did to its copy of the driver never reaches the next one. */
function checkTree() {
	const base = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-mutation-tree-'));
	const files = ['core/deleted.ahk', 'core/rewritten.ahk', 'core/kept.ahk', 'code.ahk'];
	const at = (root, file) => path.join(base, root, file);
	try {
		for (const root of ['origin', 'copy'])
			for (const file of files) {
				fs.mkdirSync(path.dirname(at(root, file)), { recursive: true });
				fs.writeFileSync(at(root, file), `${file} as it was`);
			}
		const tree = new TreeGuard(path.join(base, 'origin'), [path.join(base, 'copy')], files);
		tree.write(0, ['code.ahk'], 'a mutant');
		assert.deepEqual(tree.mend(0), [], 'what the lane writes is no damage');
		assert.equal(fs.readFileSync(at('copy', 'code.ahk'), 'utf8'), 'a mutant');
		fs.rmSync(at('copy', 'core'), { recursive: true });
		fs.mkdirSync(at('copy', 'core'));
		fs.writeFileSync(at('copy', 'core/rewritten.ahk'), 'x');
		fs.writeFileSync(at('copy', 'core/kept.ahk'), 'core/kept.ahk as it was');
		tree.write(0, ['code.ahk'], 'code.ahk as it was');
		assert.ok(tree.mend(0).includes('core/deleted.ahk'));
		for (const file of files)
			assert.equal(fs.readFileSync(at('copy', file), 'utf8'), `${file} as it was`);
		assert.deepEqual(tree.mend(0), [], 'a copy put back is whole');
	} finally {
		fs.rmSync(base, { recursive: true, force: true });
	}
}

/** Runs every case. */
async function checkAhkLane() {
	checkFunctions();
	checkCoverage();
	checkWeaving();
	checkBatches();
	await checkRounds();
	await checkAlone();
	checkRunner();
	checkTree();
}

module.exports = { checkAhkLane };
