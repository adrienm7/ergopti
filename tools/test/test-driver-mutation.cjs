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
 *    rather than in the next mutation run. A pattern or an equivalent of a file
 *    that moved away would silently measure less: each must still name a file.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { REPO_ROOT, expand, rel } = require('../lib/repo-paths.cjs');
const { CONFIG_SUFFIX, readConfig } = require('../mutation/config.cjs');
const { LuaLane } = require('../mutation/lua-lane.cjs');
const { cappedByFile, holds } = require('../mutation/verdicts.cjs');
const { applyMutant, listMutants } = require('../mutation/mutants.cjs');
const { checkAhkLane } = require('./lib/ahk-mutation-cases.cjs');
const { checkEquivalents } = require('./lib/equivalents-cases.cjs');
const { checkKillOrder } = require('./lib/kill-order-cases.cjs');
const { checkMutationCache } = require('./lib/mutation-cache-cases.cjs');
const { instrument } = require('../mutation/ahk-recorder.cjs');
const { checkLuaCoverage } = require('./lib/lua-coverage-cases.cjs');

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

checkAhkLane();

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
	const [partial] = read({
		schema: 1,
		targets: [target],
		excluded: [
			{ files: ['{ergoptia.shared}/tap_hold/fixture/**'], reason: 'only the tests load it' }
		]
	}).targets;
	assert.equal(partial.mutate(`${shared}/engine/a.lua`), true);
	assert.equal(partial.mutate(`${shared}/fixture/a.lua`), false);
	for (const [entry, refusal] of [
		[{ files: ['a.lua'] }, /"reason" is required/],
		[{ files: ['a.lua'], reason: 'no' }, /explains nothing/],
		[{ files: [], reason: 'only the tests load it' }, /a list is required/],
		[{ files: ['a.lua'], reason: 'only the tests load it', lines: 3 }, /unknown key/]
	])
		assert.throws(() => read({ schema: 1, targets: [target], excluded: [entry] }), refusal);
	const equivalent = { file: 'a.lua', source: 'x', original: '1', replacement: '2', reason: 'no' };
	assert.throws(
		() => read({ schema: 1, targets: [target], equivalents: [equivalent] }),
		/explains nothing/
	);
	const explained = { ...equivalent, reason: 'Nothing reads this value again.', occurrence: 0 };
	assert.throws(
		() => read({ schema: 1, targets: [target], equivalents: [explained] }),
		/counts from 1/
	);
	// A folder named by « * » stands for one file: two would make the entry a broad one.
	const placed = (place) =>
		read({
			schema: 1,
			targets: [target],
			equivalents: [{ ...explained, occurrence: 1, file: place }]
		}).equivalents[0].file;
	const here = path.relative(REPO_ROOT, __filename).split(path.sep).join('/');
	const base = path.posix.basename(here);
	assert.equal(placed(`{tools}/*/${base}`), here);
	assert.throws(() => placed(`{tools}/*/no-${base}`), /names 0 files, not one/);
	assert.throws(() => placed('{tools}/mutation/*.cjs'), /names \d+ files, not one/);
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

const unjudged = (file, left, capped = true) => ({ file, left, capped });
assert.deepEqual(cappedByFile([unjudged('a.ahk', 3, false)]), [], 'another reason is not named');
assert.deepEqual(
	cappedByFile([unjudged('a.ahk', 3), unjudged('b.ahk', 5), unjudged('b.ahk', 40)]).slice(1),
	['  2 mutant(s), up to 40 tests not run: b.ahk', '  1 mutant(s), up to 3 tests not run: a.ahk']
);

checkMutationCache();
checkEquivalents();

// A child script may answer the native calls itself: its report must not make one.
const reporting = instrument('F() {\n}', [{ body: 5, end: 7, arrow: false }], [1]);
assert.match(reporting, /MutationChild1\.Reach\(1\)/);
assert.doesNotMatch(reporting, /DllCall/);

const tracked = gitPaths(REPO_ROOT, ['ls-files', '-z']);

/** The patterns and equivalents of one raw configuration that name none of the files. */
function namesNothing({ targets, equivalents = [] }, files) {
	const patterns = targets.flatMap(({ mutate, tests = [] }) => [...mutate, ...tests]);
	const named = (pattern) => {
		const glob = expand(pattern.replace(/^!/, ''));
		const [stem] = glob.split(/[*?[{]/);
		return files.some((file) => file.startsWith(stem) && path.posix.matchesGlob(file, glob));
	};
	// Hundreds of entries name a few files: each is looked for once.
	const gone = new Set(
		[...new Set(equivalents.map(({ file }) => file))].filter(
			(file) => !files.includes(expand(file)) && !(file.includes('*') && named(file))
		)
	);
	return [
		...patterns.filter((pattern) => !named(pattern)),
		...equivalents.map(({ file }) => file).filter((file) => gone.has(file))
	];
}

assert.deepEqual(
	namesNothing(
		{
			targets: [{ mutate: ['kept/**/*.lua', 'moved/*.lua'], tests: ['!kept/a.lua', '!gone.lua'] }],
			equivalents: ['kept/a.lua', '*/a.lua', 'moved/a.lua', '*/b.lua'].map((file) => ({ file }))
		},
		['kept/a.lua', 'moved/deeper/a.lua']
	),
	['moved/*.lua', '!gone.lua', 'moved/a.lua', '*/b.lua']
);

const configs = tracked.filter((file) => file.endsWith(CONFIG_SUFFIX));
for (const file of configs) {
	const { excluded } = readConfig(path.join(REPO_ROOT, file));
	for (const [index, excludes] of excluded.entries())
		assert.ok(tracked.some(excludes), `${file}: excluded ${index + 1} names no file any more`);
	const raw = JSON.parse(fs.readFileSync(path.join(REPO_ROOT, file), 'utf8'));
	assert.deepEqual(namesNothing(raw, tracked), [], `${file} names files that are not there`);
}

Promise.all([checkVerdictLife(), checkKillOrder(), checkLuaCoverage()]).then(
	() =>
		console.log(`[OK] driver mutation: operators pinned, ${configs.length} configuration(s) read.`),
	(error) => {
		console.error(error);
		process.exit(1);
	}
);
