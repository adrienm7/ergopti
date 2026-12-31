// tools/mutation/in-memory/worker.cjs

/**
 * ==============================================================================
 * MODULE: Shared Process of the In-Memory Judge
 * DESCRIPTION:
 * Loads test files once, keeps their node:test cases, and runs the ones asked
 * for on the text of one source asked for.
 *
 * FEATURES & RATIONALE:
 * 1. Loading a page test costs more than running it, so a process judges many
 *    mutants. Only a script a test evaluates with vm as it runs can change that
 *    way: a source evaluated once as a test file loads belongs to fresh.cjs.
 * 2. A process shared is a process a test can spoil. It therefore never settles
 *    a kill alone: the test runs again on the original text, and says whether it
 *    is green there (« clean ») and whether the error was its own (« stray »).
 * 3. With `trace`, V8 says which characters of the source each test executes.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const Module = require('node:module');
const path = require('node:path');
const vm = require('node:vm');

const { root, file, tests, trace } = JSON.parse(process.env.ERGOPTI_IN_MEMORY_SPEC);
const target = path.join(root, file);
const original = fs.readFileSync(target, 'utf8');
const cases = new Map();
let owner = null;
let current = original;
let version = 0;
let strayed = null;

const say = (message) => new Promise((resolve) => process.send(message, resolve));
const turn = () => new Promise((resolve) => setImmediate(resolve));

// ===================================
// ======= 1/ Tests collected ========
// ===================================

/** Stands for node:test's test(): keeps the case instead of running it. */
function collect(name, options, body) {
	const run = typeof options === 'function' ? options : body;
	if (typeof name !== 'string' || typeof run !== 'function')
		throw new Error(`${owner}: a case needs a name and a body to be judged in memory`);
	const id = `${owner}::${name}`;
	if (cases.has(id)) throw new Error(`${id}: two cases of one name cannot be told apart`);
	cases.set(id, run);
}
collect.test = collect;

const load = Module._load;
Module._load = function (request, ...rest) {
	return request === 'node:test' ? collect : Reflect.apply(load, this, [request, ...rest]);
};

// ===================================
// ======= 2/ The text served ========
// ===================================

const holds = (code) => typeof code === 'string' && code.startsWith(original);
const swapped = (code) => current + code.slice(original.length);
/** The options of an evaluation, under the source's own name for the coverage. */
const named = (options) => ({
	...(typeof options === 'object' ? options : {}),
	filename: target
});

for (const [name, at] of [
	['runInContext', 1],
	['runInNewContext', 1],
	['runInThisContext', 0]
]) {
	const real = vm[name];
	vm[name] = (code, ...rest) => {
		if (!holds(code)) return real(code, ...rest);
		rest[at] = named(rest[at]);
		return real(swapped(code), ...rest);
	};
}

const Script = vm.Script;
/** A script kept by a harness is compiled again whenever the text has changed. */
vm.Script = class {
	constructor(code, options) {
		if (!holds(code)) return new Script(code, options);
		let made = null;
		let at = -1;
		const latest = () => {
			if (at !== version) made = new Script(swapped(code), named(options));
			at = version;
			return made;
		};
		for (const name of ['runInContext', 'runInNewContext', 'runInThisContext'])
			this[name] = (...args) => latest()[name](...args);
	}
};

function serve(text) {
	current = text;
	version += 1;
}

// ===================================
// ======= 3/ One case ===============
// ===================================

process.on('uncaughtException', (error) => (strayed ||= error));
process.on('unhandledRejection', (error) => (strayed ||= error || new Error('rejected')));

/** Runs one case with the part of node:test's context the page tests use. */
async function run(id) {
	const after = [];
	const context = { name: id, after: (body) => after.push(body), diagnostic() {} };
	strayed = null;
	let error = null;
	const started = performance.now();
	try {
		await cases.get(id)(context);
	} catch (thrown) {
		error = thrown || new Error('thrown empty');
	}
	for (const body of after)
		try {
			await body();
		} catch (thrown) {
			error ||= thrown;
		}
	await turn();
	await turn();
	const failed = error || strayed;
	return { ms: performance.now() - started, failed, stray: !error && Boolean(strayed) };
}

/** The first red case of a list, and what makes its verdict sure. */
async function judge({ text, ids }) {
	serve(text);
	for (const id of ids) {
		await say({ start: id });
		const { failed, stray } = await run(id);
		if (!failed) continue;
		serve(original);
		await say({ start: id });
		const again = await run(id);
		return { red: [id], sure: !stray && !again.failed };
	}
	return { red: [], sure: true };
}

/** Every red case of a list. */
async function survey({ text, ids }) {
	serve(text);
	const red = [];
	for (const id of ids) {
		await say({ start: id });
		if ((await run(id)).failed) red.push(id);
	}
	return { red, sure: true };
}

// ===================================
// ======= 4/ Coverage ===============
// ===================================

/** Marks what one script's functions executed, the inner blocks over the outer. */
function mark(executed, functions) {
	const own = new Uint8Array(executed.length);
	for (const { ranges } of functions)
		for (const { count, startOffset, endOffset } of ranges)
			own.fill(count > 0 ? 1 : 0, startOffset, endOffset);
	own.forEach((value, index) => (executed[index] |= value));
}

/** The intervals of the characters marked. */
function intervals(executed) {
	const found = [];
	for (let start = executed.indexOf(1); start >= 0; ) {
		const end = executed.indexOf(0, start);
		found.push([start, end < 0 ? executed.length : end]);
		start = end < 0 ? -1 : executed.indexOf(1, end);
	}
	return found;
}

/** Runs every case once and says what each executes. */
async function traceAll() {
	const { Session } = require('node:inspector/promises');
	const session = new Session();
	session.connect();
	await session.post('Profiler.enable');
	await session.post('Profiler.startPreciseCoverage', { callCount: true, detailed: true });
	for (const id of cases.keys()) {
		await session.post('Profiler.takePreciseCoverage');
		const { ms, failed } = await run(id);
		const { result } = await session.post('Profiler.takePreciseCoverage');
		const executed = new Uint8Array(original.length);
		for (const { url, functions } of result)
			if (url === target || url === `file://${target}`) mark(executed, functions);
		await say({
			traced: id,
			ms,
			red: failed ? String(failed.message) : '',
			ranges: intervals(executed)
		});
	}
}

(async () => {
	for (const name of tests) {
		owner = name;
		require(path.join(root, name));
	}
	if (trace) {
		await traceAll();
		await say({ done: true });
		return process.exit(0);
	}
	process.on('message', async (asked) => {
		const verdict = await (asked.all ? survey(asked) : judge(asked));
		await say({ ...verdict, rss: process.memoryUsage().rss });
	});
	await say({ ready: true });
})().catch((error) => {
	console.error(error);
	process.exit(2);
});
