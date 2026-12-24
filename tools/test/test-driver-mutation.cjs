// tools/test/test-driver-mutation.cjs

/**
 * ==============================================================================
 * MODULE: Driver Mutation Tool Contract
 * DESCRIPTION:
 * Pins the mutants the driver mutation tool lists for Lua and AutoHotkey, and the rules
 * of a module's <name>.mutation.json.
 *
 * FEATURES & RATIONALE:
 * 1. A tokenizer that loses its place would silently list fewer mutants, and a
 *    module would then reach 100 % by testing less: each construct that could
 *    hide code (comments, long strings, escapes) is followed by code here.
 * 2. The AutoHotkey lane runs only the tests it measured entering a function. A
 *    function it does not see, or a test file its trimmed runner forgets, would
 *    leave mutants to the wrong tests: each shape of both is pinned here.
 * 3. A batch weaves many mutants into one script: what it weaves, what it leaves
 *    apart and which line holds which mutant are pinned.
 * 4. Every configuration of the repository is read, so a typo in one fails now
 *    rather than in the next mutation run.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { gitPaths } = require('../lib/git-paths.cjs');
const { REPO_ROOT, rel } = require('../lib/repo-paths.cjs');
const { CONFIG_SUFFIX, readConfig } = require('../mutation/config.cjs');
const { LuaLane } = require('../mutation/lua-lane.cjs');
const { holds } = require('../mutation/verdicts.cjs');
const { instrument, readReached, recording, share } = require('../mutation/ahk-coverage.cjs');
const { judging, readSteps, refusedLine } = require('../mutation/ahk-batch.cjs');
const { stagesOf } = require('../mutation/ahk-lane.cjs');
const { openRunner } = require('../mutation/ahk-runner.cjs');
const { functionAt, listFunctions } = require('../mutation/ahk-syntax.cjs');
const { listSlots, weave } = require('../mutation/ahk-weave.cjs');
const { applyMutant, listMutants } = require('../mutation/mutants.cjs');

/** The mutated sources of one text, as « original -> replacement ». */
function swaps(source, language) {
	return listMutants(source, language).map(
		({ original, replacement }) => `${original} -> ${replacement}`
	);
}

const lua = [
	'-- a == b, "in a comment"',
	'--[==[ x < y ]==]',
	'local M = require("pkg.module")',
	'Logger.info(LOG, "wording")',
	'if a <= 2 and not b then',
	'\treturn a - 1',
	'end',
	'local t = { ["k\\""] = [[]], n = -3 }',
	't:run(true)',
	'return M'
].join('\n');
assert.deepEqual(swaps(lua, 'lua'), [
	'Logger.info(LOG, "wording") -> do end',
	'a <= 2 and not b -> true',
	'a <= 2 and not b -> false',
	'<= -> <',
	'<= -> >',
	'2 -> 3',
	'and -> or',
	'not -> ',
	'a - 1 -> nil',
	'- -> +',
	'1 -> 2',
	'"k\\"" -> ""',
	'[[]] -> "mutated"',
	'- -> ',
	'3 -> 4',
	't:run(true) -> do end',
	'true -> false',
	'M -> nil'
]);

const ahk = [
	'\uFEFF#Requires AutoHotkey v2.0',
	'; a = b',
	'/* 1 < 2',
	'*/',
	'^a::Send("x")',
	'F(A, B := 1) {',
	'\tif (A = B && !A) {',
	'\t\tSend("say `"hi`"") ; 3 > 4',
	'\t}',
	'\treturn A . "z"',
	'}'
].join('\n');
assert.deepEqual(swaps(ahk, 'ahk'), [
	'1 -> 2',
	'(A = B && !A) -> (true)',
	'(A = B && !A) -> (false)',
	'= -> !=',
	'&& -> ||',
	'! -> ',
	'Send("say `"hi`"") -> ',
	'"say `"hi`"" -> ""',
	'A . "z" -> ""',
	'"z" -> ""'
]);

const [first] = listMutants('return a == b\n', 'lua').filter(({ original }) => original === '==');
assert.equal(applyMutant('return a == b\n', first), 'return a ~= b\n');

// An assignment is removed; a declaration, a table key and a function stay.
const assignments = (source, language) =>
	listMutants(source, language)
		.filter(({ operator }) => operator === 'assignment')
		.map(({ original }) => original);
assert.deepEqual(
	assignments(
		[
			'if a then b = 2 else c.d[k] = f(x)',
			'\tor 3 end',
			'local e = 1',
			'x, y = y, x',
			'M.g = function()',
			'\th = nil',
			'end',
			't = { u = 1; v = 2 }',
			'w = not z',
			'local n <const> = 1'
		].join('\n'),
		'lua'
	),
	['b = 2', 'c.d[k] = f(x)\n\tor 3', 'x, y = y, x', 'h = nil', 't = { u = 1; v = 2 }', 'w = not z']
);
assert.deepEqual(
	assignments(
		'F(A := 1) {\n\tstatic S := 2\n\tthis.B := A\n\t\t. "c"\n\tC := Map("k", 1)\n\tC.D := true\n\tG()\n\tC.D .= "x"\n}\n',
		'ahk'
	),
	['this.B := A\n\t\t. "c"', 'C := Map("k", 1)', 'C.D := true', 'C.D .= "x"']
);

// Names every JavaScript object has, wording handed to pcall and attributes are no mutants.
assert.deepEqual(swaps('local toString <const> = constructor', 'lua'), []);
assert.deepEqual(swaps('local ok = pcall(Logger.info, LOG, "wording")', 'lua'), []);

// A replacement never merges with its neighbour.
const applied = (source, replaced) =>
	applyMutant(
		source,
		listMutants(source, 'lua').find(({ original }) => original === replaced)
	);
assert.equal(applied('local v = x+-z', '+'), 'local v = x- -z');
assert.equal(applied('return-x', '-'), 'return x');

// A condition and a value go on over the lines their operators join.
assert.deepEqual(
	swaps(
		'F(A*) {\n\tif A\n\t\t&& B {\n\t\tN := N.%A%\n\t}\n\tG(A*)\n\treturn A\n\t\t. B\n}\n',
		'ahk'
	),
	[
		'A\n\t\t&& B -> (true)',
		'A\n\t\t&& B -> (false)',
		'&& -> ||',
		'N := N.%A% -> ',
		'G(A*) -> ',
		'A\n\t\t. B -> ""'
	]
);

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
	/=> \(IsSet\(MutationReached\) \? MutationReached\(3\) : 0, X\n\t\t\. "z"\)/
);
assert.throws(() => recording('RunTests()'), /puts the state back/);
assert.match(
	recording('#Include unit/a.ahk\nTEST_STATE_PUT_BACK := ProcessStatePutBack'),
	/MutationWrite\("loading"\)\n#Include unit\/a\.ahk\nMutationWrite\("unit\/a\.ahk"\)/,
	'what a test file enters as it loads is told apart from the driver around it'
);
assert.deepEqual(
	share({ ids: [11, 12] }, [{ reached: [12, 40] }, { reached: [40] }, { reached: [11] }], [40, 11]),
	{
		reached: [
			[0, [1]],
			[2, [0]]
		],
		loading: [0]
	},
	'the coverage kept of a source names its own functions only'
);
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
const slots = listSlots(body).map(({ kind, start, end }) => `${kind[0]} ${body.slice(start, end)}`);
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
	cloth.text.includes('if (MutationSwitch.On = 6) {\nG(C,\n\t\t\t8)\n}\nelse {\nG(C,\n\t\t\t7)\n}')
);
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

assert.deepEqual(
	readSteps('ready\nunusable\t2\n4\tstarted\n4\tkilled\n5\tstarted\n5\tsurvived\n6\tstarted\n'),
	{
		states: new Map([
			[4, 'killed'],
			[5, 'survived']
		]),
		stopped: 6
	}
);
assert.equal(readSteps('7\tstarted\n7\tdamaged\n').stopped, 7, 'damaged memory settles nothing');
assert.equal(refusedLine('Z:\\a.ahk (41) : ==> Missing operand.'), 41);
assert.equal(refusedLine('ready'), null);
assert.match(judging('A()\nRunTests()\n'), /^A\(\)\nMutationJudge\(\)\n/);
assert.throws(() => judging('A()'), /RunTests/);

const shape = (tests) => stagesOf(tests).map((stage) => stage.map(({ test }) => test).join());
const timed = (...times) => times.map((ms, index) => ({ test: `t${index}`, ms }));
assert.deepEqual(shape(timed(900, 5, 400)), ['t1,t2', 't0'], 'the quickest tests judge first');
assert.deepEqual(shape(timed(5000)), ['t0'], 'a slow test alone still judges');
assert.deepEqual(shape(timed(10, 29000, 20000)), ['t0', 't2'], 'the time of one mutant is bounded');
assert.deepEqual(shape([]), []);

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
} finally {
	fs.rmSync(suite, { recursive: true, force: true });
}

const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-mutation-config-'));
try {
	const file = path.join(directory, `module${CONFIG_SUFFIX}`);
	const read = (value) => {
		fs.writeFileSync(file, JSON.stringify(value));
		return readConfig(file);
	};
	const target = { lane: 'linux', mutate: ['{ergoptia.shared}/tap_hold/**/*.lua', '!**/data/**'] };
	const [parsed] = read({ schema: 1, targets: [target] }).targets;
	const shared = `${rel('ergoptia.shared')}/tap_hold`;
	assert.equal(parsed.mutate(`${shared}/engine/a.lua`), true);
	assert.equal(parsed.mutate(`${shared}/data/a.lua`), false);
	assert.throws(() => read({ schema: 1, targets: [target], threshold: 90 }), /unknown key/);
	assert.throws(() => read({ schema: 1, targets: [{ ...target, lane: 'web' }] }), /unknown lane/);
	const equivalent = { file: 'a.lua', source: 'x', original: '1', replacement: '2', reason: 'no' };
	assert.throws(
		() => read({ schema: 1, targets: [target], equivalents: [equivalent] }),
		/explains nothing/
	);
} finally {
	fs.rmSync(directory, { recursive: true, force: true });
}

/** A lane over a small tree, whose only test runs a contract; `launches` counts the measures. */
function smallLane(folder, cache) {
	const root = rel('ergoptia.linux');
	const test = `${root}/tests/unit/test_wrapper.lua`;
	const contract = `${rel('ergoptia.shared')}/tests/lua/contract.lua`;
	const sandbox = path.join(folder, 'boxes', '0');
	const lane = new LuaLane({ driver: 'linux', files: [], roots: [sandbox], cache, repo: folder });
	lane.launches = 0;
	lane.launch = async (_worker, _files, { ERGOPTI_MUTATION_COVERAGE: out }) => {
		lane.launches += 1;
		const rows = [test, contract].map((file) => `${path.join(sandbox, file)}\t1`);
		fs.writeFileSync(out, `${rows.join('\n')}\n`);
		return { status: 0 };
	};
	return { lane, test, contract };
}

/** A verdict lasts until the code the test ran changes, a shared contract included. */
async function checkVerdictLife() {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-mutation-lane-'));
	try {
		const cache = new Map();
		const measure = async (contractText) => {
			const { lane, test, contract } = smallLane(folder, cache);
			for (const [file, text] of [
				[test, 'run()'],
				[contract, contractText]
			]) {
				fs.mkdirSync(path.join(folder, path.dirname(file)), { recursive: true });
				fs.writeFileSync(path.join(folder, file), text);
			}
			fs.mkdirSync(lane.roots[0], { recursive: true });
			await lane.measure(test, 0);
			return { state: lane.hashOf(test), launches: lane.launches };
		};
		const first = await measure('return 1');
		assert.equal(first.launches, 1);
		assert.deepEqual(await measure('return 1'), { state: first.state, launches: 0 });
		const changed = await measure('return 2');
		assert.equal(changed.launches, 1);
		assert.notEqual(changed.state, first.state);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

// A new test replacing another at the same count must judge a survivor again.
const states = { 'old.lua': '1', 'new.lua': '1' };
const verdict = (state) => ({ state, tests: [['old.lua', '1']] });
for (const [known, tests, expected] of [
	[undefined, ['old.lua'], false],
	[verdict('survived'), ['old.lua'], true],
	[verdict('survived'), ['new.lua'], false],
	[verdict('survived'), ['old.lua', 'new.lua'], false],
	[verdict('killed'), ['new.lua'], true],
	[{ state: 'killed', tests: [['old.lua', '0']] }, ['old.lua'], false]
])
	assert.equal(
		holds(known, tests, (file) => states[file]),
		expected
	);

const configs = gitPaths(REPO_ROOT, ['ls-files', '-z']).filter((file) =>
	file.endsWith(CONFIG_SUFFIX)
);
for (const file of configs) readConfig(path.join(REPO_ROOT, file));

checkVerdictLife().then(
	() =>
		console.log(`[OK] driver mutation: operators pinned, ${configs.length} configuration(s) read.`),
	(error) => {
		console.error(error);
		process.exit(1);
	}
);
