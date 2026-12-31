// tools/test/test-coverage-measure.cjs

/**
 * ==============================================================================
 * MODULE: Coverage Measure Tests
 * DESCRIPTION:
 * Runs small programs under the recorders of coverage/measure.cjs and reads what
 * it says of them: a figure that is too high hides code no test runs, and one
 * that is too low sends someone to test what is tested.
 *
 * ROOT CAUSE ENCODED:
 * The first version recognized a source by any of its top-level lines, so each
 * script that opened with `const fs = require('node:fs')` « covered » that line
 * in every other source.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { pythonExecutable } = require('../lib/host/python.cjs');
const { compare } = require('../lib/quality/literal-ratchet.cjs');
const { REPO_ROOT, rel } = require('../lib/repo-paths.cjs');
const { CompiledTexts } = require('./coverage/compiled-texts.cjs');
const { explain, readProfile } = require('./coverage/go.cjs');
const { countsOf, floorProblems, judge, readFloor } = require('./coverage/floor.cjs');
const { openLedger } = require('./coverage/ledger.cjs');
const { PythonRecorder, pythonUnits } = require('./coverage/python-recorder.cjs');
const { printAreas, share } = require('./coverage/report.cjs');
const { measuredFiles } = require('./coverage/scope.cjs');
const { ScriptReader } = require('./coverage/script-reports.cjs');
const { readSource } = require('./coverage/sources.cjs');

const HOOK = path.join(__dirname, 'coverage', 'hook.cjs');
const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'coverage-test-')));
process.on('exit', () => fs.rmSync(root, { recursive: true, force: true }));

const SOURCE = `const fs = require('node:fs');
function choose(value) {
	if (value > 1) {
		return 'many';
	}
	const word = value ? 'one' : 'none';
	return word || fs.constants;
}
function never() {
	const words = ['a function no program calls, and long enough to name its source', 'for a text that holds it word for word, whatever is around it'];
	return words;
}
module.exports = { choose, never };
`;

const SHOWN = `<script>
	let { many, words } = $props();
	function never() {
		return words.length;
	}
	const first = words[0];
</script>

{#if many}
	<p onclick={never}>{first}</p>
{:else}
	<p>{words.join(' and ')}</p>
{/if}
`;

const RUNES = `let count = $state(1);
export const counter = {
	get value() {
		return count;
	},
	never() {
		count = 0;
	}
};
`;

/** Writes a file under the planted checkout. */
function plant(name, text) {
	fs.mkdirSync(path.dirname(path.join(root, name)), { recursive: true });
	fs.writeFileSync(path.join(root, name), text);
	return path.join(root, name);
}

plant('source.cjs', SOURCE);
plant('other.cjs', "const fs = require('node:fs');\nmodule.exports = () => fs.constants;\n");
plant(
	'typed.ts',
	"export function typed(value: number): string {\n\treturn value ? 'a' : 'b';\n}\n"
);
plant('Shown.svelte', SHOWN);
plant('counter.svelte.js', RUNES);
// A short page of the site, in a folder whose name an address writes otherwise.
const PAGE = '[one]/page.js';
plant(PAGE, 'export const csr = false;\nexport function load() {\n\treturn 1;\n}\n');
const SOURCES = ['source.cjs', 'other.cjs', 'typed.ts', 'Shown.svelte', 'counter.svelte.js', PAGE];

/** What one program executes of the planted sources: each unit by its line. */
function executed(program, file = 'program.cjs', options = []) {
	const folder = path.join(root, 'reports');
	fs.rmSync(folder, { recursive: true, force: true });
	fs.mkdirSync(path.join(folder, 'texts'), { recursive: true });
	const { status, stderr } = spawnSync(
		process.execPath,
		['--no-warnings', '--require', HOOK, ...options, plant(file, program)],
		{ encoding: 'utf8', env: { ...process.env, NODE_V8_COVERAGE: folder } }
	);
	assert.equal(status, 0, stderr);
	const { ran, cut } = new ScriptReader(root, SOURCES).read(folder);
	const named = (name) => {
		const { units } = readSource(fs.readFileSync(path.join(root, name), 'utf8'), name);
		const found = ran.get(name);
		const lines = (kind) => [...found[kind]].map((index) => units[kind][index][0]);
		return { lines: lines('lines'), functions: lines('functions'), branches: lines('branches') };
	};
	return { files: [...ran.keys()].sort(), cut, named };
}

/** A required source: lines, functions, both sides of a condition. */
function testRequired() {
	const { files, named } = executed("require('./source.cjs').choose(1);");
	assert.deepEqual(files, ['source.cjs'], 'an unloaded source is not executed');
	assert.deepEqual(named('source.cjs'), {
		lines: [1, 3, 6, 7, 13],
		functions: [2],
		// Past the first condition (3), then the first side of the second one (6).
		branches: [3, 6]
	});
	const both = executed("const { choose } = require('./source.cjs'); choose(0); choose(2);");
	assert.deepEqual(both.named('source.cjs').lines, [1, 3, 4, 6, 7, 13]);
	assert.deepEqual(both.named('source.cjs').branches, [3, 3, 6]);
}

/** A text evaluated without a name, assembled with another or altered. */
function testEvaluated() {
	const evaluate = (change) =>
		executed(`const text = require('node:fs').readFileSync('${root}/source.cjs', 'utf8');
const box = { require, module: { exports: {} } };
require('node:vm').runInNewContext(${change}, box);
box.module.exports.choose(1);`);
	assert.deepEqual(evaluate('text').named('source.cjs').lines, [1, 3, 6, 7, 13]);
	const assembled = evaluate("'var before = 1;\\n' + text + '\\nvar after = 2;'");
	assert.deepEqual(assembled.named('source.cjs').lines, [1, 3, 6, 7, 13]);
	const altered = evaluate("text.replace('value > 1', 'value > 5')");
	assert.deepEqual(altered.named('source.cjs').lines, [1, 13], 'an altered function is not ours');
	assert.deepEqual(altered.named('source.cjs').functions, []);
}

/** The bug of the first version: the same imports are not the same source. */
function testSameOpening() {
	const { files } = executed("const fs = require('node:fs');\nfs.constants;\n");
	assert.deepEqual(files, []);
}

/** A loader that adds a line to a short module: its address tells which source it is. */
function testShortAndPrefixed() {
	const { files, named } = executed(
		`import { registerHooks } from 'node:module';
registerHooks({
	load(url, context, next) {
		const loaded = next(url, { ...context, format: url.includes('page.js') ? 'module' : context.format });
		if (!url.includes('page.js')) return loaded;
		return { ...loaded, source: 'const before = 1;\\n' + loaded.source };
	}
});
const { load } = await import(new URL('./%5Bone%5D/page.js?instance=1', import.meta.url).href);
load();`,
		'loader.mjs'
	);
	assert.deepEqual(files, [PAGE]);
	assert.deepEqual(named(PAGE), { lines: [1, 3], functions: [2], branches: [] });
}

/** The bug of the first hook: an imported CommonJS file could no longer require an ES module. */
function testRequiredModule() {
	plant('text.mjs', "export const text = 'a';\n");
	plant(
		'reads.cjs',
		"module.exports = require('./text.mjs').text + require('./other.cjs')().F_OK;\n"
	);
	const { named } = executed(
		"import read from './reads.cjs';\nif (read !== 'a0') throw new Error(read);\n",
		'reads.mjs'
	);
	assert.deepEqual(named('other.cjs').functions, [2]);
}

/** TypeScript, and a child process the program starts. */
function testTypesAndChildren() {
	const typed = executed("import { typed } from './typed.ts';\ntyped(1);\n", 'program.mjs');
	assert.deepEqual(typed.named('typed.ts'), { lines: [2], functions: [1], branches: [2] });
	const child = executed(`require('node:child_process').execFileSync(process.execPath, [
	'-e', "require('${root}/other.cjs')()"], { env: {} });`);
	assert.deepEqual(child.named('other.cjs').functions, [2], 'a cleared environment is followed');
}

/** The process that starts the test files has no inspector: it stays green, and they are read. */
function testStartedByTheRunner() {
	const program = "require('node:test')('one', () => require('./other.cjs')());";
	const { named } = executed(program, 'one.test.cjs', ['--test']);
	assert.deepEqual(named('other.cjs').functions, [2]);
}

/** A component, through the JavaScript the site's harness makes of it. */
function testComponent() {
	fs.symlinkSync(path.join(REPO_ROOT, 'node_modules'), path.join(root, 'node_modules'));
	const [{ code }] = readSource(SHOWN, 'Shown.svelte').compiled;
	plant('Shown.mjs', code);
	const shown = (many) =>
		executed(
			`import { render } from 'svelte/server';
import Shown from './Shown.mjs';
const { body } = render(Shown, { props: { many: ${many}, words: ['a', 'b'] } });
if (!body.includes('${many ? '<p>a</p>' : 'a and b'}')) throw new Error(body);`,
			'show.mjs'
		).named('Shown.svelte');
	const [one, both] = [shown(true), shown(false)];
	assert.deepEqual(one.functions, [], 'nobody pressed the text');
	assert.ok(one.lines.includes(6) && one.lines.includes(9) && one.lines.includes(10));
	assert.ok(!one.lines.includes(12) && both.lines.includes(12));
	assert.ok(!one.lines.includes(4) && !both.lines.includes(10));
	assert.deepEqual([one.branches, both.branches], [[9], [9]], 'one side each');
}

/** A script with runes, compiled for a render then for a page. */
function testRunes() {
	for (const [side, { code }] of readSource(RUNES, 'counter.svelte.js').compiled.entries()) {
		plant('counter.mjs', code);
		const { lines, functions } = executed(
			"import { counter } from './counter.mjs';\nif (counter.value !== 1) throw new Error('lost');",
			'count.mjs'
		).named('counter.svelte.js');
		assert.deepEqual([lines, functions], [[1, 2, 4], [3]], `side ${side}: nobody called never`);
	}
}

/** A line whose glob the bundler replaced by its files is still told; one it dropped is not. */
function testGlob() {
	const code =
		"const before = 1;\nconst files = import.meta.glob('./*.txt', {\n\tquery: '?raw'\n});\n";
	const ran = "const before = 1;\nconst files = { './a.txt': () => 1 };\n";
	const [first, second] = [0, code.indexOf('const files')];
	const dropped = code.indexOf('query');
	const segments = [first, second, dropped].map((at) => [at, at]);
	const source = { file: 'Glob.svelte', text: code, compiled: [{ code, segments }] };
	const [{ placed }] = new CompiledTexts([source]).placesIn('changed', ran, 'site/Glob.svelte');
	assert.deepEqual(
		[first, second, dropped].map((at) => placed(at)),
		[[first], [ran.indexOf('const files')], []]
	);
}

/** A program that leaves no right on what it writes is read all the same. */
function testTightUmask() {
	const { named } = executed("process.umask(0o777);\nrequire('./other.cjs')();");
	assert.deepEqual(named('other.cjs').functions, [2]);
}

/** A report cut by the end of its process is said, not read as nothing. */
function testCutReport() {
	const folder = path.join(root, 'cut');
	fs.mkdirSync(folder);
	fs.writeFileSync(path.join(folder, 'coverage-1-1-0.json'), '{"result":[');
	assert.equal(new ScriptReader(root, SOURCES).read(folder).cut, 1);
}

const PYTHON = `"""Text."""

import sys


def choose(value):
    """Text."""
    if value:
        return "a"
    else:
        return "b"


def never():
    return 1


choose(len(sys.argv) > 1)
`;

/** The Python recorder, with an interpreter started with a cleared environment. */
function testPython() {
	const script = plant('script.py', PYTHON);
	const units = pythonUnits(pythonExecutable(), [script])[script];
	assert.deepEqual(units.lines, [3, 8, 9, 11, 15, 18]);
	assert.deepEqual(units.branches, [
		[8, 9],
		[8, 11]
	]);
	const file = path.relative(REPO_ROOT, script);
	const recorder = new PythonRecorder(pythonExecutable(), path.join(root, 'environment'), [
		{ file, units }
	]);
	const target = path.join(root, 'python-lines');
	const { PYTHON: python } = recorder.begin(target);
	assert.equal(spawnSync(python, ['-I', script], { env: {} }).status, 0);
	const ran = new Map();
	recorder.read(target, ran);
	const { lines, functions, branches } = ran.get(file);
	assert.deepEqual(
		[...lines].map((index) => units.lines[index]),
		[3, 8, 11, 18]
	);
	assert.deepEqual(
		[...functions].map((index) => units.functions[index][2]),
		['choose']
	);
	assert.deepEqual([...branches], [1]);
}

/** The ledger: a red check covers nothing, an entry dies with its source. */
function testLedger() {
	const scope = { scripts: ['source.cjs'], python: [] };
	const checks = [{ id: 'one' }, { id: 'two' }];
	const left = () => openLedger(root, scope, {}).measured(checks);
	const ran = { 'source.cjs': { lines: [0, 1], functions: [0], branches: [] } };
	const answer = { passed: true, seconds: 1, cut: 0, unseen: null, ran };
	const ledger = openLedger(root, scope, {});
	assert.deepEqual(left().missing, ['one', 'two']);
	ledger.keep(checks[0], answer);
	ledger.keep(checks[1], { ...answer, passed: false });
	const measured = left();
	assert.deepEqual(measured.red, ['two']);
	const [file] = measured.files;
	assert.equal(file.all.lines - file.left.lines.length, 2);
	assert.deepEqual(file.left.functions, [{ line: 9, name: 'never' }]);
	assert.throws(() => judge(measured, { files: {} }), /not whole/);
	ledger.keep(checks[1], answer);
	const floor = { files: countsOf(left()) };
	judge(left(), floor);
	fs.appendFileSync(path.join(root, 'source.cjs'), '// changed\n');
	assert.throws(() => judge(left(), floor), /source\.cjs: lines/);
	assert.equal(compare(countsOf(left()), floor.files).falls.length, 0);
}

/** A prototype is measured and shown, and adds nothing to the total. */
function testApart() {
	const print = console.log;
	const place = { line: 1 };
	const TOOLS = rel('tools');
	const entry = (file, left) => ({
		file,
		all: { lines: 4, functions: 1, branches: 2 },
		left: { lines: left, functions: [], branches: [] }
	});
	const said = [];
	console.log = (line) => said.push(line.replace(/\s+/g, ' '));
	try {
		const files = [
			entry(`${TOOLS}/build/one.cjs`, [place]),
			entry(`${TOOLS}/prototypes/core/two.cjs`, [place, place, place, place])
		];
		printAreas({ files, missing: [], red: [], cut: [], unseen: [] });
	} finally {
		console.log = print;
	}
	assert.deepEqual(said.slice(1), [
		`${TOOLS}/build (1) 3/4 75.00 % 1/1 100.00 % 2/2 100.00 %`,
		'all (1) 3/4 75.00 % 1/1 100.00 % 2/2 100.00 %',
		'apart, kept for after 2.0 (TODO.md) (1) 0/4 0.00 % 1/1 100.00 % 2/2 100.00 %'
	]);
}

/** The committed floor: its sources exist, and no count was typed without its total. */
function testCommittedFloor() {
	const { scripts, python } = measuredFiles(REPO_ROOT);
	const sources = [...scripts, ...python];
	assert.deepEqual(floorProblems(readFloor(), sources), []);
	const [kept] = sources;
	const written = (files, total) => ({ files, totals: { files: 1, total, ...files[kept] } });
	assert.deepEqual(floorProblems(written({ [kept]: { lines: 2 } }, 2), sources), []);
	assert.match(floorProblems(written({ [kept]: { lines: 2 } }, 1), sources)[0], /totals/);
	// The kinds are totaled in the order the first files name them, whatever that is.
	const ordered = { files: { [kept]: { lines: 2, branches: 1 } } };
	ordered.totals = { files: 1, total: 3, branches: 1, lines: 2 };
	assert.deepEqual(floorProblems(ordered, sources), []);
	assert.match(floorProblems(written({ [kept]: { lines: 0 } }, 0), sources)[0], /lines 0 is no/);
	assert.match(floorProblems(written({ [kept]: { words: 2 } }, 2), sources)[0], /words 2 is no/);
	const gone = { files: { gone: { lines: 1 } }, totals: { files: 1, total: 1, lines: 1 } };
	assert.deepEqual(floorProblems(gone, sources), ['gone is measured no more: take it out']);
}

/** A process its parent kills as soon as it has the answer writes nothing at its end. */
function testKilledAfterItsAnswer() {
	plant(
		'killed.cjs',
		`const { choose } = require('./source.cjs');
const { never } = require('./source.cjs');
// One report names both functions and not the script: the first is not the furthest.
process.on('message', (value) => process.send([choose(value), never().length]));
process.send('ready');`
	);
	const { files, cut, named } = executed(`
const child = require('node:child_process').fork('${root}/killed.cjs');
child.on('message', (said) => (said === 'ready' ? child.send(2) : child.kill('SIGKILL')));`);
	assert.deepEqual([files, cut], [['source.cjs'], 0]);
	// Read now: the next program takes the place of these reports.
	const answered = named('source.cjs');
	const whole = executed(
		"const { choose, never } = require('./source.cjs'); choose(2); never();"
	).named('source.cjs');
	assert.ok(whole.lines.includes(4) && whole.functions.length === 2);
	for (const kind of ['lines', 'functions', 'branches'])
		assert.deepEqual(answered[kind].sort(), whole[kind].sort());
}

/** A report its process was killed in the middle of is known as such, any other cut one is told. */
function testKilledWhileWriting() {
	const folder = path.join(root, 'halves');
	fs.mkdirSync(folder);
	for (const pid of [7, 8]) fs.writeFileSync(path.join(folder, `coverage-${pid}-1-0.json`), '{');
	fs.writeFileSync(path.join(folder, 'writing-7-0'), '');
	assert.equal(new ScriptReader(root, SOURCES).read(folder).cut, 1);
}

/** Go tells a block once for each package that saw it: one that ran it is enough. */
function testGo() {
	const profile = [
		'mode: set',
		'm/a.go:3.2,4.5 2 0',
		'm/a.go:3.2,4.5 2 1',
		'm/a.go:3.2,9.1 1 0',
		'm/b.go:7.1,8.2 3 1',
		'm/b.go:7.1,8.2 3 0',
		''
	];
	assert.deepEqual(readProfile(profile.join('\n')), { all: 6, ran: 5, left: ['m/a.go:3'] });
	assert.throws(() => readProfile('mode: set\n'), /holds no statement/);
	const reasons = [
		{ file: 'a.go', source: 'return err', reason: 'why' },
		{ file: 'a.go', source: 'gone()', reason: 'old' }
	];
	// One reason answers for one place: the same line further down needs its own.
	assert.deepEqual(
		explain(['a.go:2', 'a.go:3'], reasons, () => 'if bad {\n\treturn err\n\treturn err\n'),
		{ explained: ['a.go:2: why'], open: ['a.go:3: return err'], stale: ['a.go: gone()'] }
	);
}

testRequired();
testEvaluated();
testSameOpening();
testShortAndPrefixed();
testRequiredModule();
testTypesAndChildren();
testStartedByTheRunner();
testComponent();
testRunes();
testGlob();
testTightUmask();
testCutReport();
testPython();
testLedger();
testApart();
testCommittedFloor();
testKilledAfterItsAnswer();
testKilledWhileWriting();
testGo();
// A share is never rounded up to the goal.
assert.equal(share(99999, 100000), '99999/100000 99.99 %');
assert.equal(share(5, 5), '5/5 100.00 %');
console.log('PASS coverage measure: what ran is what is counted');
