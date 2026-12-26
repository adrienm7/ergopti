// tools/mutation/ahk-batch.cjs

/**
 * ==============================================================================
 * MODULE: Batch Judge
 * DESCRIPTION:
 * Judges the woven mutants of one script in one AutoHotkey process: for each
 * one it switches the mutant on and runs the tests that can see it.
 *
 * FEATURES & RATIONALE:
 * 1. A kill is believed only when the same test fails with the mutant, passes
 *    at once without it and fails again with it: what an earlier mutant left in
 *    memory cannot make that pattern.
 * 2. A test that stays red without the mutant shows damaged memory: the process
 *    ends there and the mutants left get another one.
 * 3. A mutant no test kills here keeps a doubt, since a value remembered from
 *    before can hide it. The lane gives it a process of its own.
 * 4. The script first tries each test without any mutant, and names it before it
 *    does. The patience of the judge covers one test and not all of them, and a
 *    test that never ends is left out by its name: the batch then runs again whole.
 * 5. A test that fails there without any mutant is said once, with the run it
 *    failed and its message, and the next batches of that source leave it out.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const wine = require('../test/lib/wine-host.cjs');
const { childFile, childInclude, forgetChildren, tellChildren, TOLD } = require('./ahk-child.cjs');
const { runScript } = require('./ahk-process.cjs');
const { SWITCH, weave } = require('./ahk-weave.cjs');
const { KillOrder } = require('./kill-order.cjs');

const START = '\nRunTests()';
// A mutant silent for this long, beyond its tests' own time, seems to run for ever.
// It is only set aside: its own process, far more patient, gives the verdict.
const SILENCE_MS = 5000;
const PATIENCE = 3;
const LOADING_MS = 120000;
// The runs of a test before the first mutant.
const TRIES = 2;
// Mutants judged by one process, and the test time each may take there.
const BATCH = 250;
const BATCH_TEST_MS = 2000;
const QUOTED_OUTPUT = 300;

/** The runner's own code; it reads « number, test ordinals » lines and writes « number, state » lines. */
const JUDGE = `
MutationTell(Line) {
	FileAppend(Line . "\`n", EnvGet("ERGOPTI_MUTATION_STEPS"), "UTF-8-RAW")
}
MutationSet(Number) {
	; What the child scripts of the next test read as they load (ahk-child.cjs).
	static Told := EnvGet("ERGOPTI_MUTATION_TOLD")
	Held := FileOpen(Told, "w", "UTF-8-RAW")
	Held.Write("class ${TOLD} {\`n\`tstatic Mutant := " . Number . ", Log := ''\`n}\`n")
	Held.Close()
	${SWITCH}.On := Number
}
; The verdict of one test, by the rules of RunTests; Why says what failed it.
MutationPasses(Entry, &Why := "") {
	Why := ""
	AuxMark := _TestLlmAuxMark()
	if TEST_STATE_PUT_BACK
		TEST_STATE_PUT_BACK.Call()
	ResidueMark := _TestResidueHeld()
	Passed := true
	try {
		try Entry.callback.Call()
		finally {
			LeakedCritical := A_IsCritical != 0
			if LeakedCritical
				Critical("Off")
		}
		if LeakedCritical || _TestLlmAuxLeaked(AuxMark) != ""
			Passed := false, Why := "it left the script critical or an LLM worker in flight"
	} catch Any as Raised
		Passed := false, Why := Raised is Error ? Raised.Message : "it threw " . Type(Raised)
	Left := _TestResidueLeft(ResidueMark, _TestResidueHeld())
	if Left != ""
		Passed := false, Why .= (Why == "" ? "" : "; ") . "it left " . Left
	return Passed
}
; Why a test cannot judge several mutants, or nothing: it has to pass twice.
MutationUnfit(Entry) {
	if !IsObject(Entry)
		return "the runner does not register it"
	for Turn in ["first", "second"]
		if !MutationPasses(Entry, &Why)
			return Turn . " run: " . RegExReplace(Why, "\\s+", " ")
	return ""
}
; The tests of a mutant, those that killed another one lately first.
MutationOrder(Ordinals, Killers) {
	Own := Map(), Order := []
	for Ordinal in Ordinals
		Own[Ordinal] := true
	for Killer in Killers
		if Own.Has(Killer)
			Order.Push(Killer), Own.Delete(Killer)
	for Ordinal in Ordinals
		if Own.Has(Ordinal)
			Order.Push(Ordinal)
	return Order
}
MutationJudge() {
	global _TEST_RUN_STARTED
	; Only a child script of a test loads the mutated file: a child answers once for
	; the whole process, so it cannot judge several mutants.
	if !IsSet(${SWITCH}) {
		MutationTell("absent")
		ExitApp(0)
	}
	_TEST_RUN_STARTED := true
	ByName := Map()
	ByName.CaseSense := "On"
	for Entry in TEST_REGISTRY
		ByName[_TestFileKey(Entry.file) . "\`t" . Entry.name] := Entry
	Tests := []
	for Line in StrSplit(FileRead(EnvGet("ERGOPTI_MUTATION_TESTS"), "UTF-8"), "\`n")
		if Line != ""
			Tests.Push(ByName.Get(Line, 0))
	Unfit := []
	for Index, Entry in Tests {
		MutationTell("trying\`t" . Index)
		Unfit.Push(MutationUnfit(Entry))
	}
	Killers := []
	MutationTell("ready")
	for Index, Why in Unfit
		if Why != ""
			MutationTell("unusable\`t" . Index . "\`t" . SubStr(Why, 1, ${QUOTED_OUTPUT}))
	for Line in StrSplit(FileRead(EnvGet("ERGOPTI_MUTATION_PLAN"), "UTF-8"), "\`n") {
		if Line == ""
			continue
		Fields := StrSplit(Line, "\`t"), Number := Integer(Fields[1]), State := "survived"
		MutationTell(Number . "\`tstarted")
		for Ordinal in MutationOrder(StrSplit(Fields[2], ","), Killers) {
			if Unfit[Integer(Ordinal)] != ""
				continue
			Entry := Tests[Integer(Ordinal)]
			MutationSet(Number)
			Red := !MutationPasses(Entry)
			MutationSet(0)
			if !Red
				continue
			if !MutationPasses(Entry) {
				MutationTell(Number . "\`tdamaged")
				ExitApp(3)
			}
			MutationSet(Number)
			Red := !MutationPasses(Entry)
			MutationSet(0)
			if !MutationPasses(Entry) {
				MutationTell(Number . "\`tdamaged")
				ExitApp(3)
			}
			if Red {
				State := "killed"
				for At, Killer in Killers
					if Killer == Ordinal {
						Killers.RemoveAt(At)
						break
					}
				Killers.InsertAt(1, Ordinal)
				break
			}
		}
		MutationTell(Number . "\`t" . State)
	}
	MutationTell("done")
	ExitApp(0)
}
`;

/** Turns a runner into one that judges a batch. */
function judging(runner) {
	const parts = runner.split(START);
	if (parts.length !== 2) throw new Error('run_all.ahk no longer starts its tests with RunTests()');
	return `${parts[0]}\nMutationJudge()${parts[1]}${JUDGE}`;
}

/**
 * Judges some mutants in one process.
 * @param {object} session Open wine-host session.
 * @param {object} desktop One of its desktops.
 * @param {{runner: string, told: string}} scripts Absolute paths of a judging runner
 *   and of the file its child scripts read (ahk-child.cjs).
 * @param {{file: string, test: string, ms: number}[]} tests Every test the batch needs; file is below tests/.
 * @param {{number: number, tests: number[]}[]} mutants Their switch numbers and the
 *   indexes of their tests, in the order to run them.
 * @returns {Promise<{states: Map<number, string>, stopped: number|null, trying: number|null, unusable: Map<number, string>, refusedLine: number|null, output: string}>}
 *   states holds the settled mutants; stopped is the one the process ended on;
 *   trying is the index of the test it ended on before any mutant; unusable gives,
 *   by index, why each test that fails there without any mutant does.
 */
async function judgeBatch(session, desktop, { runner, told }, tests, mutants) {
	const dir = fs.mkdtempSync(path.join(session.root, 'batch-'));
	const at = (name) => path.join(dir, name);
	// The suite's own key of a test file (_TestFileKey).
	const key = (file) => file.toLowerCase();
	fs.writeFileSync(
		at('tests.txt'),
		tests.map(({ file, test }) => `${key(file)}\t${test}\n`).join('')
	);
	fs.writeFileSync(
		at('plan.txt'),
		mutants
			.map((mutant) => `${mutant.number}\t${mutant.tests.map((index) => index + 1)}\n`)
			.join('')
	);
	const patience =
		SILENCE_MS + PATIENCE * Math.max(0, ...mutants.map((mutant) => costOf(mutant, tests)));
	let size = -1;
	let progress = Date.now();
	let limit = LOADING_MS;
	const read = () =>
		fs.existsSync(at('steps.txt')) ? fs.readFileSync(at('steps.txt'), 'utf8') : '';
	const { output } = await runScript(session, desktop, runner, {
		dir,
		env: {
			ERGOPTI_MUTATION_TESTS: wine.windowsPath(at('tests.txt')),
			ERGOPTI_MUTATION_PLAN: wine.windowsPath(at('plan.txt')),
			ERGOPTI_MUTATION_STEPS: wine.windowsPath(at('steps.txt')),
			ERGOPTI_MUTATION_TOLD: wine.windowsPath(told),
			ERGOPTI_AHK_RESULTS_FILE: wine.windowsPath(at('results.tap'))
		},
		stop: () => {
			const now = fs.existsSync(at('steps.txt')) ? fs.statSync(at('steps.txt')).size : 0;
			if (now !== size) {
				[size, progress] = [now, Date.now()];
				limit = limitAfter(readSteps(read()), tests, patience);
			}
			return Date.now() - progress > limit ? 'silence' : null;
		}
	});
	const steps = read();
	fs.rmSync(dir, { recursive: true, force: true });
	return { ...readSteps(steps), refusedLine: refusedLine(output), output };
}

/**
 * How long the script may stay silent after the steps it wrote: while it loads,
 * while it tries one test, or while it judges one mutant.
 */
function limitAfter({ ready, trying }, tests, patience) {
	if (ready) return patience;
	return LOADING_MS + (trying === null ? 0 : TRIES * PATIENCE * tests[trying].ms);
}

/** The time the tests of one mutant take together. */
function costOf(mutant, tests) {
	return mutant.tests.reduce((total, index) => total + tests[index].ms, 0);
}

/** Reads the lines a judging runner wrote. */
function readSteps(steps) {
	const states = new Map();
	const unusable = new Map();
	let stopped = null;
	let trying = null;
	const ready = /^ready$/m.test(steps);
	const absent = steps.startsWith('absent');
	for (const line of steps.split('\n').filter(Boolean)) {
		const [number, state, why] = line.split('\t');
		if (!state) continue;
		if (number === 'trying') trying = ready ? null : Number(state) - 1;
		else if (number === 'unusable') unusable.set(Number(state) - 1, why);
		else if (state === 'started') stopped = Number(number);
		else if (state === 'killed' || state === 'survived') {
			states.set(Number(number), state);
			stopped = null;
		}
	}
	return { states, stopped, ready, trying, absent, unusable };
}

/** The line AutoHotkey refused to load the script for, or null. */
function refusedLine(output) {
	const refusal = /\((\d+)\) : ==> /.exec(output);
	return refusal ? Number(refusal[1]) : null;
}

/** Judges the mutants of a lane, many in each process. */
class BatchJudge {
	/** @param {object} parts session, roots, tree, suite, runner, reaching and each of the lane. */
	constructor(parts) {
		Object.assign(this, parts);
		this.order = new KillOrder();
		// The mutants every test entering their code let live.
		this.met = new Set();
		// For each woven source, the tests its batches leave out: they fail, end the
		// process or block it without any mutant.
		this.aside = new Map();
	}

	/**
	 * Judges most of some mutants: first with their likeliest tests, then, those
	 * still alive, with every test that enters their code.
	 * @param {{mutant: object}[]} jobs The mutants.
	 * @param {(job: object, state: string) => void} record Told « killed » or
	 *   « survived »; a mutant it is told nothing of needs its own process.
	 * @param {number|null} deadline Epoch milliseconds after which no batch starts.
	 */
	async settle(jobs, record, deadline) {
		const every = (mutant) => this.sorted(mutant);
		const likeliest = (mutant) => this.likeliest(mutant);
		const alive = [];
		const first = (job, state) => (state === 'survived' ? alive.push(job) : record(job, state));
		await this.round(jobs, likeliest, first, deadline);
		await this.round(alive, every, record, deadline);
	}

	/** Judges some mutants once, with the tests chosen for each. */
	async round(jobs, choose, record, deadline) {
		const files = new Map();
		for (const job of jobs)
			if (this.reaching(job.mutant)[0].length > 0)
				files.set(job.mutant.file, [...(files.get(job.mutant.file) || []), job]);
		const batches = [...files.values()].flatMap((list) =>
			Array.from({ length: Math.ceil(list.length / BATCH) }, (_, index) =>
				list.slice(index * BATCH, (index + 1) * BATCH)
			)
		);
		await this.each(batches, async (batch, worker) => {
			const left = [batch];
			while (left.length > 0 && !(deadline && Date.now() > deadline))
				left.unshift(...(await this.settleOnce(worker, left.shift(), choose, record)));
		});
	}

	/** The path of a test file below the suite. */
	below(file) {
		return path.posix.relative(this.suite, file);
	}

	/** The tests entering a mutant's function, the nearest first. */
	sorted(mutant) {
		return this.order.sort(mutant.file, this.reaching(mutant)[0], (test) => test);
	}

	/**
	 * The tests entering a mutant's function, the nearest first, within a batch's
	 * time. A test too long for it leaves its place to the next ones.
	 */
	likeliest(mutant) {
		const sorted = this.sorted(mutant);
		let left = BATCH_TEST_MS;
		const fitting = sorted.filter(({ ms }) => {
			if (ms > left) return false;
			left -= ms;
			return true;
		});
		return fitting.length > 0 ? fitting : sorted.slice(0, 1);
	}

	/**
	 * Runs one process, and returns the lists of mutants other processes can
	 * still judge. The mutant that ended it is left out, as is the one the
	 * script does not load with.
	 */
	async settleOnce(worker, jobs, choose, record) {
		const cloth = weave(
			jobs[0].mutant.source,
			jobs.map(({ mutant }) => mutant),
			childInclude(this.roots[worker])
		);
		const result = await this.run(worker, jobs, choose, cloth);
		for (const [number, state] of result.states) {
			const job = jobs[number - 1];
			const whole = choose(job.mutant).length === this.reaching(job.mutant)[0].length;
			if (state === 'survived' && whole && !result.spared.has(number)) this.met.add(job.mutant);
			record(job, state);
		}
		const lists = [cloth.full, ...openMutants(cloth, result)];
		// The same mutants again only without the test this process ended on.
		const again = result.trying !== null;
		return lists
			.filter((list) => list.length > 0 && (again || list.length < jobs.length))
			.map((list) => list.map((index) => jobs[index]));
	}

	/** The numbers of the mutants a test could not judge, having failed without any mutant. */
	spared(unusable, listed, mutants, source) {
		for (const [index, why] of unusable) this.setAside(source, listed[index], `fails (${why})`);
		return new Set(
			mutants
				.filter(({ tests }) => tests.some((at) => unusable.has(at)))
				.map(({ number }) => number)
		);
	}

	/** Leaves a test out of the next batches of a source; the woven text may be its fault. */
	setAside(source, { file, test }, fault) {
		console.log(
			`  windows: woven ${source}: « ${test} » (${file}) ${fault} without any mutant; its mutants run apart`
		);
		this.aside.set(source, (this.aside.get(source) || new Set()).add(`${file}\t${test}`));
	}

	/** The tests of a list still allowed in the batches of a source. */
	withoutAside(source, tests) {
		const aside = this.aside.get(source) || new Set();
		return tests.filter(({ file, test }) => !aside.has(`${this.below(file)}\t${test}`));
	}

	/** Writes the woven source and its runner, and runs them once. */
	async run(worker, jobs, choose, { text, woven }) {
		const [{ mutant }] = jobs;
		const tests = new Map();
		const apart = new Set();
		const mutants = woven.map((index) => {
			const chosen = choose(jobs[index].mutant);
			const list = this.withoutAside(mutant.file, chosen);
			if (list.length < chosen.length) apart.add(index + 1);
			for (const test of list) if (!tests.has(test)) tests.set(test, tests.size);
			return { number: index + 1, tests: list.map((test) => tests.get(test)) };
		});
		const listed = [...tests.keys()].map(({ file, test, ms }) => ({
			file: this.below(file),
			test,
			ms
		}));
		const at = (file) => path.join(this.roots[worker], file);
		const runner = at(path.posix.join(this.suite, `mutation_batch_${worker}.ahk`));
		const files = [...new Set(listed.map(({ file }) => file))].sort();
		fs.writeFileSync(runner, judging(this.runner.write(files)));
		this.tree.write(worker, mutant.paths, text);
		tellChildren(this.roots[worker]);
		const scripts = { runner, told: childFile(this.roots[worker]) };
		try {
			const desktop = this.session.desktops[worker];
			const result = await judgeBatch(this.session, desktop, scripts, listed, mutants);
			if (result.trying !== null) this.setAside(mutant.file, listed[result.trying], 'never ends');
			const failing = this.spared(result.unusable, listed, mutants, mutant.file);
			return { ...result, spared: new Set([...apart, ...failing]) };
		} finally {
			forgetChildren(this.roots[worker]);
			this.tree.write(worker, mutant.paths, mutant.source);
			// A mutant can delete the runner itself.
			fs.rmSync(runner, { force: true });
			const mended = this.tree.mend(worker);
			if (mended.length > 0)
				console.log(
					`  windows: mutants of ${mutant.file} changed ${mended.length} driver files, put back: ${mended[0]}`
				);
		}
	}
}

/** The two halves of a list, or nothing of a single mutant: it is judged alone. */
function halves(list) {
	const middle = Math.ceil(list.length / 2);
	return list.length > 1 ? [list.slice(0, middle), list.slice(middle)] : [];
}

/**
 * The woven mutants another process can still judge after one ended, as the
 * lists to run. One mutant the script does not load with never condemns the
 * others: its line names a few, and halves of those find it. A test that never
 * ends condemns none of them. A source this process never loads leaves all its
 * mutants to processes of their own.
 */
function openMutants(
	{ woven, owners },
	{ states, stopped, trying = null, absent, refusedLine: line, output }
) {
	if (absent) return [];
	if (trying !== null) return [woven];
	if (line !== null) {
		const guilty = new Set(owners[line - 1] || woven);
		return [woven.filter((index) => !guilty.has(index)), ...halves([...guilty])];
	}
	if (woven.length > 0 && states.size === 0 && stopped === null) {
		const said = output.trim().slice(-QUOTED_OUTPUT);
		console.log(`  windows: a batch of ${woven.length} mutants judged none: ${said}`);
		return halves(woven);
	}
	return [woven.filter((index) => !states.has(index + 1) && index + 1 !== stopped)];
}

module.exports = { BatchJudge, judging, limitAfter, openMutants, readSteps, refusedLine };
