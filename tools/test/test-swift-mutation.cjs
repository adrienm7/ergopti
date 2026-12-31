// tools/test/test-swift-mutation.cjs

/**
 * ==============================================================================
 * MODULE: Swift Mutation Lane Contract
 * DESCRIPTION:
 * Pins the mutants the lane lists for a small Swift program, the text it weaves
 * them into, and what that program answers with each one on.
 *
 * FEATURES & RATIONALE:
 * 1. A woven mutant must answer as the same change written by hand: a wrong
 *    switch would report a survivor as killed, or hide it. Each one is compiled
 *    alone and compared, which needs no part of the launcher.
 * 2. The fixture holds the shapes that broke the first weaver: a defer, which
 *    ran at once under a condition; an unnamed closure parameter; a try inside a
 *    condition; an error number read after the switch.
 * 3. The runs of a selection are started for real where Linux sets the limit: a
 *    run with too many names never started, and stopped a measure hours in.
 * 4. The cage is entered for real where Linux allows it: a test that makes itself
 *    root inside must still find the host's disk closed, and a cage that could not
 *    be closed must start nothing at all.
 * 5. Without a Swift toolchain (Windows, most Linux hosts) only what needs none
 *    is checked, and the check says so.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { REACHED, readReached, watchReached } = require('../mutation/swift/cage.cjs');
const { MAX_NAMES_BYTES, judgeAttempts, judgeRuns, runsOf } = require('../mutation/swift-lane.cjs');
const Woven = require('../mutation/swift/woven-build.cjs');

const CAGE = path.join(__dirname, '../mutation/swift/cage.sh');
/** A cage opens in well under a second: past this, it hangs. */
const CAGE_MS = 60_000;

const SOURCE = `import Glibc

struct Refused: Error {}
enum Kind: String { case low = "é", high }
var trace: [String] = []
func log(_ text: String) { trace.append("logged") }
func note(_ text: String) { trace.append(text) }

func checked(_ value: Int) throws -> Int {
	if value > 8 { throw Refused() }
	return value
}

func grade(_ count: Int, _ names: [String]) throws -> String {
	defer {
		note("left")
		note("again")
	}
	log("wording")
	guard try checked(count) >= 3, !names.isEmpty else { return "none" }
	var total = 0
	total += names.filter { $0 != "b" }.count * 2
	while true {
		total -= 1
		if total < count { break }
	}
	return names[0] + (total == 2 ? "two" : "\\(-total)")
}

func missing(_ path: String) -> Bool {
	if open(path, O_RDONLY) >= 0 { return false }
	let failure = errno
	return failure == ENOENT
}

func unused() { note("never") }
func withoutDescriptors() { note("full") }
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
func onlyForTests() -> Int { return 7 }
#endif

func answers() -> String {
	var lines = [Kind.low.rawValue, String(missing("/nowhere/at/all"))]
	for (count, names) in [(2, ["a"]), (3, []), (3, ["a", "b", "c"]), (5, ["a", "b", "c"]), (9, ["a"])] {
		lines.append((try? grade(count, names)) ?? "refused")
	}
	return (lines + trace).joined(separator: "|")
}
`;
// Its last part runs when no file can be opened any more, as some tests of the launcher do.
const MAIN = `import Glibc
print(answers())
var none = rlimit(rlim_cur: 0, rlim_max: 0)
setrlimit(__rlimit_resource_t(RLIMIT_NOFILE.rawValue), &none)
withoutDescriptors()
`;
const EXPECTED = [
	'"é" -> "?" [build]',
	'trace.append("logged") ->  [woven]',
	'"logged" -> "" [woven]',
	'trace.append(text) ->  [woven]',
	'value > 8 -> true [woven]',
	'value > 8 -> false [woven]',
	'> -> >= [woven]',
	'> -> <= [woven]',
	'8 -> 9 [woven]',
	'value -> 0 [woven]',
	'defer {\n\t\tnote("left")\n\t\tnote("again")\n\t} ->  [woven]',
	'note("left") ->  [woven]',
	'"left" -> "" [woven]',
	'note("again") ->  [woven]',
	'"again" -> "" [woven]',
	'log("wording") ->  [woven]',
	'try checked(count) >= 3 -> true [woven]',
	'try checked(count) >= 3 -> false [woven]',
	'!names.isEmpty -> true [woven]',
	'!names.isEmpty -> false [woven]',
	'>= -> > [woven]',
	'>= -> < [woven]',
	'3 -> 4 [woven]',
	'! ->  [woven]',
	'"none" -> "" [woven]',
	'0 -> 1 [woven]',
	'+= -> -= [woven]',
	'* -> / [woven]',
	'!= -> == [woven]',
	'"b" -> "?" [woven]',
	'2 -> 3 [woven]',
	'-= -> += [woven]',
	'1 -> 2 [woven]',
	'total < count -> true [woven]',
	'total < count -> false [woven]',
	'< -> <= [woven]',
	'< -> >= [woven]'
];
// A loop without an end: the program is stopped.
const ENDLESS_MS = 2000;
// What the program answers without any mutant.
const USUAL = `é|true|none|none|atwo|a-3|refused${'|logged|left|again'.repeat(5)}\n`;

const describe = ({ original, replacement, form }) => `${original} -> ${replacement} [${form}]`;

/** Compiles a program; answers whether the compiler took it, and where it lies. */
function compile(folder, name, sources) {
	const files = Object.entries(sources).map(([file, text]) => {
		const target = path.join(folder, name, file);
		fs.mkdirSync(path.dirname(target), { recursive: true });
		fs.writeFileSync(target, text);
		return target;
	});
	const products = path.join(folder, name, 'program');
	return { ...Woven.swift('swiftc', ['-Onone', ...files, '-o', products]), products };
}

function answer(program, active) {
	fs.writeFileSync(path.join(path.dirname(program), 'mutation-active'), String(active));
	const { stdout, error } = spawnSync(program, { encoding: 'utf8', timeout: ENDLESS_MS });
	return error ? 'no end' : stdout;
}

/** The parts of the first program the woven text reaches without any mutant. */
function reached(program) {
	const folder = path.dirname(program);
	watchReached(folder);
	answer(program, 0);
	const sites = readReached(folder);
	fs.rmSync(path.join(folder, REACHED));
	return new Set(sites);
}

/** Weaves the fixture into programs, as the lane does the launcher. */
function weavePrograms(folder, weaver, file) {
	const build = (index, { woven }) => {
		const sources = {
			'sample.swift': woven[file],
			'main.swift': MAIN,
			'MutationSwitch.swift': fs.readFileSync(Woven.SWITCH, 'utf8')
		};
		return compile(folder, `woven-${index}`, sources);
	};
	return Woven.buildPrograms({ weaver, files: [file], build });
}

/** Checks that each mutant answers behind the switch as it does written by hand. */
function sameAnswers(folder, mutants, { programs, invalid }) {
	const usual = answer(programs[0].products, 0);
	let changed = 0;
	for (const mutant of mutants.filter(({ form }) => form === 'woven')) {
		const text = SOURCE.slice(0, mutant.start) + mutant.replacement + SOURCE.slice(mutant.end);
		const sources = { 'sample.swift': text, 'main.swift': MAIN };
		const alone = compile(folder, `alone-${mutant.id}`, sources);
		assert.equal(alone.ok, !invalid.has(mutant.id), `${describe(mutant)}: does it compile?`);
		if (!alone.ok) continue;
		const expected = answer(alone.products, 0);
		const { products } = programs.find((one) => one.mutants.has(mutant.id));
		assert.equal(
			answer(products, mutant.id),
			expected,
			`${describe(mutant)}: the switch disagrees`
		);
		if (expected !== usual) changed += 1;
	}
	return { usual, changed };
}

/** Checks that a run names the parts it went through, and no other. */
function checkReach(mutants, program) {
	const sites = reached(program);
	const siteOf = (original) => mutants.find((mutant) => mutant.original === original).site;
	assert.ok(sites.has(siteOf('note("left")')) && sites.has(siteOf('"two"')));
	assert.ok(sites.has(siteOf('note("full")')), 'a part that runs without a free descriptor');
	assert.ok(!sites.has(siteOf('note("never")')), 'a part that does not run');
}

function checkRefusals() {
	const answerOf = (text, spans) => ({
		woven: { '/x/a.swift': text },
		spans: { '/x/a.swift': spans },
		mutants: [
			{ id: 1, operator: 'comparison', original: '<' },
			{ id: 2, operator: 'number', original: '1' },
			{ id: 3, operator: 'assignment', original: 'value = 1' },
			{ id: 4, operator: 'statement', original: 'stop()' },
			{ id: 5, operator: 'assignment', original: '(first, second) = both' }
		]
	});
	const spans = [
		{ start: 10, end: 40, owners: [1] },
		{ start: 20, end: 25, owners: [2] },
		{ start: 50, end: 60, owners: [3] },
		{ start: 62, end: 70, owners: [4] },
		{ start: 5, end: 8, owners: [5] }
	];
	const text = `${'x'.repeat(80)}\n`;
	const refused = (column, words) => [
		...Woven.refusals(`/tmp/a.swift:1:${column}: error: ${words}\n`, answerOf(text, spans))
	];
	const gaveUp = 'the compiler is unable to type-check this expression in reasonable time';
	assert.deepEqual(refused(22, 'no such operator'), [2], 'the innermost part');
	assert.deepEqual(refused(12, 'no such operator'), [1]);
	assert.deepEqual(refused(9, 'mismatch'), [1], 'the part that follows the place');
	assert.deepEqual(refused(9, gaveUp), [1, 2], 'every choice of an expression it gave up on');
	assert.deepEqual(refused(75, 'missing return in a function'), [4], 'the nearest removal above');
	assert.deepEqual(refused(75, "constant 'value' used before being initialized"), [3]);
	for (const name of ['first', 'second'])
		assert.deepEqual(refused(75, `constant '${name}' used before being initialized`), [5]);
	assert.throws(() => refused(75, 'something else'), /fails outside a mutant/);
}

/** Checks how a selection is cut into runs, by time and by what one argument holds. */
function checkRuns() {
	const lasting = (ms) => () => ms;
	assert.deepEqual(runsOf([], lasting(1)), []);
	assert.deepEqual(
		runsOf(['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'], lasting(500)),
		[['a'], ['b', 'c', 'd', 'e', 'f', 'g'], ['h']],
		'each run may last longer than the one before'
	);
	const names = Array.from(
		{ length: 4000 },
		(_, index) => `Module.Tests/test${'x'.repeat(60)}${index}`
	);
	const runs = runsOf(names, lasting(0));
	assert.deepEqual(runs.flat(), names, 'no test is lost or run twice');
	for (const run of runs) {
		assert.ok(run.join(',').length <= MAX_NAMES_BYTES);
		if (process.platform !== 'linux') continue;
		const { error, status } = spawnSync('/bin/true', [run.join(',')]);
		assert.ok(!error && status === 0, `a run does not start: ${error}`);
	}
	const full = ['x'.repeat(MAX_NAMES_BYTES - 2), 'y'];
	assert.deepEqual(runsOf(full, lasting(0)), [full], 'the last byte is used');
	assert.equal(runsOf([full[0], 'yz'], lasting(0)).length, 2);
	assert.deepEqual(
		runsOf([full[0], 'bb', 'cc', 'dd'], lasting(250)),
		[[full[0]], ['bb', 'cc'], ['dd']],
		'a run cut by its names does not let the next one last longer'
	);
}

/** What a program tries from inside the cage, first as itself, then as root of a room of its own. */
const ESCAPES = `
tried() { if "\${@:2}" 2>/dev/null; then echo "$1: yes"; else echo "$1: no"; fi; }
written() { echo x > "$1"; }
export -f tried written
attempts='
	tried "is root" test "$(id -u)" = 0
	tried "writes its own disk" written /tmp/mark
	tried "writes the checkout" written "$1/mark"
	tried "reaches a network" written /dev/tcp/192.0.2.1/9
'
bash -c "$attempts" user "$1"
unshare --user --map-root-user --mount bash -c "$attempts"'
	tried "opens the checkout" mount -o remount,bind,rw "$1"
	tried "opens the disk" mount -o remount,bind,rw /
	mkdir /tmp/again && mount --rbind / /tmp/again
	tried "opens another view" mount -o remount,bind,rw /tmp/again
	tried "writes through it" written "/tmp/again$1/mark"
' root "$1"
`;
const KEPT_IN = [
	'is root: no',
	'writes its own disk: yes',
	'writes the checkout: no',
	'reaches a network: no',
	'is root: yes',
	'writes its own disk: yes',
	'writes the checkout: no',
	'reaches a network: no',
	'opens the checkout: no',
	'opens the disk: no',
	'opens another view: no',
	'writes through it: no'
];

/** The cage holds even a root of its own, and starts nothing when it cannot be closed. */
function checkCage() {
	const rooms = ['--user', '--map-root-user', '--mount', '--pid', '--net', '--fork', 'true'];
	if (process.platform !== 'linux' || spawnSync('unshare', rooms).status !== 0) {
		console.log(
			'[OK] swift mutation: this host opens no room of its own, so the cage is not tried.'
		);
		return;
	}
	const base = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-swift-cage-'));
	try {
		const folder = path.join(base, 'stage');
		const outside = path.join(base, 'mark');
		fs.mkdirSync(folder);
		const enter = (cage, ...command) =>
			spawnSync(cage, [folder, ...command], { encoding: 'utf8', timeout: CAGE_MS });
		const { status, stdout, stderr } = enter(CAGE, 'bash', '-c', ESCAPES, 'cage', base);
		assert.equal(status, 0, stderr);
		assert.deepEqual(stdout.trim().split('\n'), KEPT_IN);
		assert.ok(!fs.existsSync(outside), 'nothing was written outside');
		// The same script, with each step that closes the cage refused by the kernel.
		const text = fs.readFileSync(CAGE, 'utf8');
		const steps = {
			'pivot_root . .': 'pivot_root . nowhere',
			'umount -l .': 'umount -l ./nowhere'
		};
		fs.symlinkSync(path.join(path.dirname(CAGE), 'commands'), path.join(base, 'commands'));
		for (const [step, refused] of Object.entries(steps)) {
			assert.equal(text.split(`\n${step}\n`).length, 2, `the cage closes with ${step}`);
			const broken = path.join(base, 'broken.sh');
			fs.writeFileSync(broken, text.replace(`\n${step}\n`, `\n${refused}\n`), { mode: 0o755 });
			const open = enter(broken, 'echo', 'started');
			assert.notEqual(open.status, 0, `${refused} stops the run`);
			assert.equal(open.stdout, '', `${refused}: nothing was started`);
			assert.match(open.stderr, /nowhere/, `${refused} is what stopped it`);
		}
	} finally {
		fs.rmSync(base, { recursive: true, force: true });
	}
}

/** Checks what a run may say of a mutant: nothing, when it fails without it as well. */
async function checkVerdicts() {
	const selection = [['a', 'b'], ['c']];
	const judge = async (said, disturbed = []) => {
		const asked = [];
		const notice = async (ids) => (asked.push(ids.join('')), said[ids.join('')] || 'survived');
		const verdict = await judgeRuns(selection, notice, async (ids) => {
			return !disturbed.includes(ids.join(''));
		});
		return { ...verdict, asked };
	};
	assert.deepEqual(await judge({}), {
		state: 'survived',
		tests: ['a', 'b', 'c'],
		asked: ['ab', 'c']
	});
	for (const dead of ['killed', 'timeout']) {
		assert.deepEqual(await judge({ ab: dead }), { state: dead, tests: ['a', 'b'], asked: ['ab'] });
		assert.deepEqual(
			await judge({ ab: dead }, ['ab']),
			{ state: 'survived', tests: ['a', 'b', 'c'], asked: ['ab', 'c', 'a', 'b'] },
			'a run that fails without the mutant kills nothing, and hides none of its tests'
		);
		assert.deepEqual(
			await judge({ ab: dead, b: dead }, ['ab']),
			{ state: dead, tests: ['b'], asked: ['ab', 'c', 'a', 'b'] },
			'a test of such a run still kills alone'
		);
	}
	const lacking = await judge({ ab: 'needs a Mac', a: 'needs a Mac' });
	assert.equal(lacking.state, 'not run', 'a mutant only a Mac can judge is no survivor');
	assert.deepEqual(lacking.asked, ['ab', 'c', 'a', 'b']);
	assert.equal((await judge({ ab: 'needs a Mac' })).state, 'survived');
	assert.deepEqual(selection, [['a', 'b'], ['c']], 'the selection is left as it was');
}

/** Checks that one stall of the machine is no verdict: what counts happens each time. */
async function checkAttempts() {
	const red = { status: 1 };
	const late = { status: null, timedOut: true };
	const green = { status: 0 };
	const lacking = { status: 1, needsMac: true };
	const cases = [
		[[late, green], 'survived', 'a run that is late once and then passes notices nothing'],
		[[late, late], 'timeout', 'a run that is late each time does'],
		[[late, red], 'killed', 'a run that never passes notices the mutant, late or not'],
		[[red, late], 'timeout'],
		[[red, red], 'killed'],
		[[red, green], 'survived'],
		[[green], 'survived', 'a run that passes is not repeated'],
		[[lacking], 'needs a Mac'],
		[[late, lacking], 'needs a Mac']
	];
	for (const [answers, verdict, why] of cases) {
		const left = [...answers];
		assert.equal(await judgeAttempts(async () => left.shift(), 2), verdict, why);
		assert.equal(left.length, 0, `${verdict}: every answer was asked for`);
	}
	assert.equal(await judgeAttempts(async () => late, 1), 'timeout', 'one attempt may be asked for');
}

async function main() {
	checkRefusals();
	checkRuns();
	await checkAttempts();
	await checkVerdicts();
	checkCage();
	if (!Woven.toolchain()) {
		console.log(
			'[OK] swift mutation: errors are read right; no Swift toolchain here to weave with.'
		);
		return;
	}
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-swift-lane-'));
	try {
		const file = path.join(folder, 'sample.swift');
		fs.writeFileSync(file, SOURCE);
		const weaver = Woven.buildWeaver(folder);
		const { mutants } = Woven.weave(weaver, [file]);
		assert.deepEqual(mutants.slice(0, EXPECTED.length).map(describe), EXPECTED);
		const [from, to] = ['#if ERGOPTI_GUARDIAN', '#endif'].map((mark) => SOURCE.indexOf(mark));
		assert.ok(from > 0 && to > from, 'the fixture holds code compiled for tests alone');
		assert.ok(
			mutants.every(({ start }) => start < from || start > to),
			'code compiled for tests alone is not judged'
		);
		for (const { start, end, original } of mutants)
			assert.equal(SOURCE.slice(start, end), original, 'offsets index the JavaScript string');
		const built = weavePrograms(folder, weaver, file);
		const { usual, changed } = sameAnswers(folder, mutants, built);
		assert.equal(usual, USUAL);
		checkReach(mutants, built.programs[0].products);
		console.log(`[OK] swift mutation: ${mutants.length} mutants, ${changed} change the answer.`);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
