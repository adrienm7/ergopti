// tools/test/test-pinned-read-fixer.cjs

/**
 * ==============================================================================
 * MODULE: Pinned Source-Read Fixer
 * DESCRIPTION:
 * What the fixer rewrites, refuses and prints on a planted driver.
 *
 * ROOT CAUSE ENCODED:
 * A failed Git command was read as « nothing staged » and a test folder without
 * a test as « nothing to convert »: both passed without reading anything.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { rel } = require('../lib/repo-paths.cjs');
const { withScratchRepository } = require('./lib/scratch-repository.cjs');
const { main, selectorCandidates } = require('../lint/fix-pinned-source-reads.cjs');

const DRIVER = rel('ergoptia.macos');
const inDriver = (file) => `${DRIVER}/${file}`;

/** The planted modules, and the selector each one can be named by. */
const MODULES = {
	'core/alpha.lua':
		'local function alpha_only()\nend\nlocal function shared_name()\nend\n' +
		'function M.build()\nend\n',
	'core/beta.lua': 'local BETA_LIMIT   = 3\nfunction M.build()\nend\n',
	'core/gamma.lua': 'function M.build()\nend\nlocal key = "menu.gamma.label_key"\n',
	'core/twin.lua': 'local function shared_name()\nend\nfunction M.build()\nend\n',
	'init.lua': 'function Driver:start_everything()\nend\n',
	'tests/support.lua': 'local function alpha_only()\nend\n',
	// Only Lua modules are production sources.
	'data.json': 'local function alpha_only()'
};
const ALPHA = 'local function alpha_only';
const BETA = 'local BETA_LIMIT';
const GAMMA = '"menu.gamma.label_key"';

/** What a converted read at a read site looks like. */
const readSite = (indent, variable, module, selector) =>
	`${indent}-- Selected by a declaration unique to ${module} rather than by\n` +
	`${indent}-- path, so moving or splitting the module cannot turn this invariant\n` +
	`${indent}-- into a path error.\n` +
	`${indent}local ${variable} = helpers.read_driver_source(${JSON.stringify(selector)})\n` +
	`${indent}helpers.assert_true(${variable} ~= nil, "${module} source must be locatable")\n`;
const helperDoc = (indent) =>
	`${indent}-- Takes a selector unique to one production file rather than that file's\n` +
	`${indent}-- path, so moving or splitting a module cannot turn these invariants into\n` +
	`${indent}-- path errors.\n`;

/** Each test file: its text, what it becomes, the pins converted and the refusals. */
const CASES = {
	'var-then-open': {
		text:
			'it("a", function()\n' +
			'\tlocal path = helpers.driver_root() .. "/core/alpha.lua"\n' +
			'\tlocal fh = io.open(path, "r")\n' +
			'\thelpers.assert_true(fh ~= nil, "open")\n' +
			'\tlocal src = fh:read("*a")\n' +
			'\tfh:close()\n' +
			'end)\n',
		fixed: `it("a", function()\n${readSite('\t', 'src', 'core/alpha.lua', ALPHA)}end)\n`,
		converted: 1
	},
	'inline-open': {
		text:
			'local fh = assert(io.open(driver_root() .. "init.lua", "r"), "init")\n' +
			'if not fh then return end\n' +
			'local body = fh:read("*a"); fh:close()\n' +
			'local other = io.open(root .. "./core/beta.lua", "r")\r\n' +
			'if not other then error("no beta") end\r\n' +
			'local text = other:read("*a")\r\n' +
			'other:close()\r\n',
		fixed:
			readSite('', 'body', 'init.lua', 'function Driver:start_everything') +
			readSite('', 'text', 'core/beta.lua', BETA),
		converted: 2
	},
	'a refused read beside a converted one': {
		text:
			'local a = io.open(root .. "core/twin.lua", "r")\n' +
			'local x = a:read("*a")\n' +
			'local b = io.open(root .. "core/gamma.lua", "r")\n' +
			'local y = b:read("*a")\n' +
			'local c = io.open(root .. "core/absent.lua", "r")\n' +
			'local z = c:read("*a")\n',
		fixed:
			'local a = io.open(root .. "core/twin.lua", "r")\n' +
			'local x = a:read("*a")\n' +
			readSite('', 'y', 'core/gamma.lua', GAMMA) +
			'local c = io.open(root .. "core/absent.lua", "r")\n' +
			'local z = c:read("*a")\n',
		converted: 1,
		blocked: [
			'core/twin.lua [no declaration or constant unique to it]',
			'core/absent.lua [no declaration or constant unique to it]'
		]
	},
	'a helper and its wrapper': {
		text:
			'\tlocal function read_source(rel, marker)\n' +
			'\t\tlocal fh = io.open(helpers.driver_root() .. rel, "r")\n' +
			'\t\tlocal src = fh:read("*a")\n' +
			'\t\tfh:close()\n' +
			'\t\tassert(src, "cannot open " .. rel)\n' +
			'\t\treturn src \n' +
			'\tend\n' +
			'\tlocal function pinned(rel)\n' +
			'\t\treturn read_source(rel)\n' +
			'\tend\n' +
			'\tlocal a = read_source("core/alpha.lua", "m")\n' +
			'\tlocal b = read_source("./core/beta.lua")\n' +
			'\tlocal c = pinned("core/alpha.lua") .. pinned("core/beta.lua")\n' +
			'\tlocal d = pinned("core/alpha.lua") -- kept\n' +
			'\tother:read_source("*a")\n' +
			'\thelpers.read_source("x.lua")\n',
		fixed:
			helperDoc('\t') +
			'\tlocal function read_source(selector, marker)\n' +
			'\t\tlocal src = helpers.read_driver_source(selector)\n' +
			'\t\tassert(src, "cannot open " .. selector)\n' +
			'\t\treturn src \n' +
			'\tend\n' +
			helperDoc('\t') +
			'\tlocal function pinned(selector)\n' +
			'\t\treturn read_source(selector)\n' +
			'\tend\n' +
			`\tlocal a = read_source("${ALPHA}", "m")\n` +
			`\tlocal b = read_source("${BETA}") -- ./core/beta.lua\n` +
			`\tlocal c = pinned("${ALPHA}") .. pinned("${BETA}") -- core/beta.lua\n` +
			`\tlocal d = pinned("${ALPHA}") -- kept\n` +
			'\tother:read_source("*a")\n' +
			'\thelpers.read_source("x.lua")\n',
		converted: 5
	},
	'a helper reading through a local path': {
		text:
			'local function load(name)\n' +
			'\tlocal path = driver_root() .. name\n' +
			'\tlocal fh = io.open(path, "r")\n' +
			'\tlocal src = fh:read("*a")\n' +
			'\treturn src \n' +
			'end\n' +
			'load("core/beta.lua")\n',
		fixed:
			helperDoc('') +
			'local function load(selector)\n' +
			'\tlocal src = helpers.read_driver_source(selector)\n' +
			'\treturn src \n' +
			'end\n' +
			`load("${BETA}") -- core/beta.lua\n`,
		converted: 1
	},
	'a wrapper around a helper an earlier run converted': {
		text:
			'local function read_source(selector)\n' +
			'\treturn helpers.read_driver_source(selector)\n' +
			'end\n' +
			'local function check(rel)\n' +
			'\treturn read_source(rel)\n' +
			'end\n' +
			'check("core/beta.lua")\n',
		fixed:
			'local function read_source(selector)\n' +
			'\treturn helpers.read_driver_source(selector)\n' +
			'end\n' +
			helperDoc('') +
			'local function check(selector)\n' +
			'\treturn read_source(selector)\n' +
			'end\n' +
			`check("${BETA}") -- core/beta.lua\n`,
		converted: 1
	},
	'a wrapper around a helper that already takes a selector': {
		text:
			'local function source_of(symbol)\n' +
			'\tlocal found = helpers.read_driver_source(symbol)\n' +
			'\treturn found\n' +
			'end\n' +
			'local function check(rel)\n' +
			'\treturn source_of(rel)\n' +
			'end\n' +
			'check("core/beta.lua")\n',
		fixed:
			'local function source_of(symbol)\n' +
			'\tlocal found = helpers.read_driver_source(symbol)\n' +
			'\treturn found\n' +
			'end\n' +
			helperDoc('') +
			'local function check(selector)\n' +
			'\treturn source_of(selector)\n' +
			'end\n' +
			`check("${BETA}") -- core/beta.lua\n`,
		converted: 1
	},
	'a converted helper given a path again': {
		text:
			'local function read_source(selector)\n\treturn helpers.read_driver_source(selector)\nend\n' +
			'local function pinned(selector)\n\treturn read_source(selector)\nend\n' +
			'local function check(rel)\n\treturn pinned(rel)\nend\n' +
			'pinned("core/beta.lua")\ncheck("core/gamma.lua")\n',
		fixed:
			'local function read_source(selector)\n\treturn helpers.read_driver_source(selector)\nend\n' +
			'local function pinned(selector)\n\treturn read_source(selector)\nend\n' +
			helperDoc('') +
			'local function check(selector)\n\treturn pinned(selector)\nend\n' +
			'pinned("core/beta.lua")\n' +
			`check(${JSON.stringify(GAMMA)}) -- core/gamma.lua\n`,
		converted: 1
	},
	'a helper that names its path twice': {
		text:
			'local function twice(rel)\n\tlocal f = io.open(root .. rel, "r")\n\tlocal s = f:read("*a")\n' +
			'\tassert(s, rel)\n\treturn s, rel\nend\ntwice("core/beta.lua")\n',
		fixed:
			helperDoc('') +
			'local function twice(selector)\n\tlocal s = helpers.read_driver_source(selector)\n' +
			'\tassert(s, selector)\n\treturn s, selector\nend\n' +
			`twice("${BETA}") -- core/beta.lua\n`,
		converted: 1
	},
	'helpers left alone': {
		text:
			// A helper that forwards nothing, beside one already converted.
			'local function done(selector)\n\treturn helpers.read_driver_source(selector)\nend\n' +
			// Reads nothing its parameter names.
			'local function other(rel)\n\treturn rel\nend\nother("core/beta.lua")\n' +
			// No call with a literal.
			'local function unused(rel)\n\tlocal f = io.open(root .. rel, "r")\n\tlocal s = f:read("*a")\n\treturn s\nend\n' +
			// Every call names a file outside the driver.
			'local function corpus(rel)\n\tlocal f = io.open(SHARED .. rel, "r")\n\tlocal s = f:read("*a")\n\treturn s\nend\n' +
			'corpus("corpus/a.json")\n' +
			// Two files that no declaration tells apart, one of them absent.
			'local function twins(rel)\n\tlocal f = io.open(root .. rel, "r")\n\tlocal s = f:read("*a")\n\treturn s\nend\n' +
			'twins("core/beta.lua")\ntwins("core/twin.lua")\n' +
			'local function gone(rel)\n\tlocal f = io.open(root .. rel, "r")\n\tlocal s = f:read("*a")\n\treturn s\nend\n' +
			'gone("core/beta.lua")\ngone("core/absent.lua")\n',
		converted: 0,
		blocked: [
			'core/twin.lua [no declaration or constant unique to it]',
			'gone("core/absent.lua") [not a driver source file]'
		]
	}
};

/** Runs the command and keeps what it prints. */
function said(root, ...argv) {
	const lines = [];
	const { log, error } = console;
	console.log = console.error = (line) => lines.push(line.replace(/\x1b\[\d+m/g, ''));
	try {
		return { status: main(argv, root), lines };
	} finally {
		Object.assign(console, { log, error });
	}
}

/** Each selector class, longest first, and nothing that is not a key. */
function selectors() {
	const body = [
		'local function short_one()',
		'local function longer_name()',
		'local function four()',
		'function M.module_fn()',
		'function M.a_longer_module_fn()',
		'function Obj.method_one()',
		'function Obj:method_two_long()',
		'local LIMIT_A = 1',
		'local LIMIT_LONGER\t= 2',
		'local Short = 3',
		'  local function indented_one()',
		'x = "i18n.key.of.module"',
		'y = "a much longer log marker - here"',
		'z = "core/elsewhere.lua"',
		'w = "too_short_key"',
		'v = ") .. string.upper(k or "'
	].join('\n');
	assert.deepEqual(selectorCandidates(body), [
		'local function longer_name',
		'local function short_one',
		'function M.a_longer_module_fn',
		'function M.module_fn',
		// Every method, the module's own included.
		'function M.a_longer_module_fn',
		'function Obj:method_two_long',
		'function Obj.method_one',
		'function M.module_fn',
		'local LIMIT_LONGER',
		'local LIMIT_A',
		'"a much longer log marker - here"',
		'"i18n.key.of.module"'
	]);
}

function command(repo) {
	const staged = stage(repo);
	judged(repo, staged);
	fixedAndGone(repo, staged);
}

/** Commits the planted driver, then stages the tests; returns what a run says of them. */
function stage({ root, write, git, remove }) {
	for (const [file, text] of Object.entries(MODULES)) write(inDriver(file), text);
	const tests = Object.fromEntries(
		Object.keys(CASES).map((name, index) => [name, inDriver(`tests/unit/test_${index}.lua`)])
	);
	git('add', '-A');
	git('commit', '-q', '-m', 'driver');
	const ok = { status: 0, lines: ['[OK] No pinned source reads in staged tests.'] };
	assert.deepEqual(said(root), ok, 'nothing staged');

	for (const [name, { text }] of Object.entries(CASES)) write(tests[name], text);
	// Not judged: not staged, not Lua, not a driver test, or staged then deleted.
	const pinned = CASES['var-then-open'].text;
	write(inDriver('tests/test_unstaged.lua'), pinned);
	write(inDriver('tests/test_notes.txt'), pinned);
	write(inDriver('core/test_outside.lua'), pinned);
	write(inDriver('tests/test_deleted.lua'), pinned);
	git('add', '--', ...Object.values(tests), inDriver('tests/test_notes.txt'));
	git('add', '--', inDriver('core/test_outside.lua'), inDriver('tests/test_deleted.lua'));
	remove(inDriver('tests/test_deleted.lua'));

	const names = Object.keys(CASES).sort((a, b) => (tests[a] < tests[b] ? -1 : 1));
	const report = (verb) =>
		names
			.filter((name) => CASES[name].converted)
			.map((name) => `${verb}: ${tests[name]} (${CASES[name].converted} read(s))`);
	const offenders = names.flatMap((name) =>
		(CASES[name].blocked ?? []).map((why) => `${tests[name]} -> ${why}`)
	);
	const blocked = [
		'[BLOCKED] Staged test(s) read driver source by a pinned path:',
		...offenders.map((offender) => `  ${offender}`),
		'\n  These could not be converted automatically. Where the note says the module\n' +
			'  has no unique declaration, read_driver_source would return several files\n' +
			'  concatenated — and if the test compares positions inside the source, that\n' +
			'  silently changes what it asserts. Make the assertion order-independent\n' +
			'  first, then use helpers.read_driver_source(symbol).'
	];
	return { tests, names, report, offenders, blocked, ok };
}

/** A report and a survey write nothing, --fix writes each expected text. */
function judged({ root, read }, { tests, report, offenders, blocked }) {
	const checked = said(root);
	assert.equal(checked.status, 1);
	assert.deepEqual(
		checked.lines.filter((line) => !line.startsWith('convertible') && !blocked.includes(line)),
		[]
	);
	assert.deepEqual(checked.lines.slice(-blocked.length), blocked);
	assert.deepEqual(checked.lines.slice(0, -blocked.length).sort(), report('convertible').sort());
	for (const [name, { text }] of Object.entries(CASES))
		assert.equal(read(tests[name]), text, `a report writes nothing: ${name}`);

	const survey = said(root, '--all');
	assert.equal(survey.status, 0);
	const total = Object.values(CASES).reduce((sum, one) => sum + one.converted, 0);
	// The survey reads every test, the unstaged one too.
	assert.ok(
		survey.lines.includes(
			`\nsurvey: ${total + 1} auto-convertible, ${offenders.length} need a human`
		),
		survey.lines.join('\n')
	);
	assert.deepEqual(
		survey.lines.slice(-offenders.length).sort(),
		offenders.map((offender) => `  ${offender}`).sort()
	);

	const fixed = said(root, '--fix');
	assert.equal(fixed.status, 1, 'a read that stays pinned still blocks');
	assert.deepEqual(fixed.lines.slice(0, -blocked.length).sort(), report('fixed').sort());
	for (const [name, one] of Object.entries(CASES))
		assert.equal(read(tests[name]), one.fixed ?? one.text, name);
}

/** A staged pin alone, then a test tree that is gone. */
function fixedAndGone({ root, git }, { offenders, ok }) {
	// With nothing left to refuse, a staged pin is an error until --fix converts it.
	git('reset', '-q');
	git('add', '--', inDriver('tests/test_unstaged.lua'));
	const lone = inDriver('tests/test_unstaged.lua');
	assert.deepEqual(said(root), {
		status: 1,
		lines: [
			`convertible: ${lone} (1 read(s))`,
			'[ERROR] 1 pinned source read(s) in staged tests.',
			'  Run `npm run fix:pinned-reads` to convert them automatically.'
		]
	});
	assert.deepEqual(said(root, '--fix'), { status: 0, lines: [`fixed: ${lone} (1 read(s))`] });
	assert.deepEqual(said(root), ok);
	assert.deepEqual(
		said(root, '--all', '--fix').lines.at(-offenders.length - 1),
		`\nsurvey: 0 converted, ${offenders.length} need a human`
	);

	// One refused read alone blocks too.
	git('reset', '-q');
	const single = inDriver('tests/unit/test_one.lua');
	fs.writeFileSync(
		path.join(root, single),
		'local a = io.open(root .. "core/twin.lua", "r")\nlocal x = a:read("*a")\n'
	);
	git('add', '--', single);
	assert.equal(said(root).status, 1);
	assert.equal(
		said(root).lines[1],
		`  ${single} -> core/twin.lua [no declaration or constant unique to it]`
	);
	fs.rmSync(path.join(root, single));
	git('reset', '-q');

	// A test tree without a test is a moved tree.
	fs.rmSync(path.join(root, inDriver('tests')), { recursive: true });
	assert.throws(() => said(root, '--all'), {
		message: `no test_*.lua under ${path.join(root, inDriver('tests'))}; the path is stale.`
	});
}

selectors();
withScratchRepository(command);
// Outside a repository, Git's failure is the command's.
const bare = fs.mkdtempSync(path.join(os.tmpdir(), 'pinned-fixer-'));
try {
	assert.throws(() => said(bare), /Command failed: git diff --cached/);
} finally {
	fs.rmSync(bare, { recursive: true, force: true });
}
// The committed tree, from the command line.
const run = spawnSync(
	process.execPath,
	[require.resolve('../lint/fix-pinned-source-reads.cjs'), '--all'],
	{ encoding: 'utf8' }
);
assert.equal(run.status, 0, run.stderr);
assert.match(run.stdout, /survey: \d+ auto-convertible, \d+ need a human/);
// Loading the module for its functions fixes nothing.
const loaded = spawnSync(
	process.execPath,
	['-e', `require(${JSON.stringify(require.resolve('../lint/fix-pinned-source-reads.cjs'))})`],
	{ encoding: 'utf8' }
);
assert.deepEqual([loaded.status, loaded.stdout], [0, '']);
console.log('pinned source-read fixer: ok');
