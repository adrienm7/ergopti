// tools/test/coverage/hook.cjs

/**
 * ==============================================================================
 * MODULE: Coverage Hook
 * DESCRIPTION:
 * Preloaded in every Node process of a measured check. V8 itself writes what the
 * process executed (NODE_V8_COVERAGE); this writes beside it the text of each
 * script, and what the pages of a browser the check drives executed.
 *
 * FEATURES & RATIONALE:
 * 1. V8 names a script by its address only. Many checks evaluate a source with
 *    `vm`, without a name, or from a copy that is gone when the report is read:
 *    the text alone says which source ran.
 * 2. The texts are read when the process exits, from the debugger of V8, so
 *    nothing is slowed or replaced while the check runs.
 * 3. A page's scripts run in the browser, out of V8's report: Playwright's own
 *    coverage records them, and a page is read before it closes.
 * 4. A bundle built in memory for such a page is given its source map, which
 *    alone leads from it back to the sources.
 * 5. A process its parent kills writes no report: a forked one writes what it
 *    executed before it answers.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const fs = require('node:fs');
const inspector = require('node:inspector');
const Module = require('node:module');
const path = require('node:path');
const { fileURLToPath, pathToFileURL } = require('node:url');
const v8 = require('node:v8');
const { threadId } = require('node:worker_threads');

// The originals: a test may replace the functions of these modules.
const { appendFileSync, chmodSync, existsSync, mkdirSync, renameSync, unlinkSync, writeFileSync } =
	fs;
const { join } = path;
const folder = process.env.NODE_V8_COVERAGE;
// A package of ours installed from its tarball is ours still.
const FOREIGN = /^node:|[\\/]node_modules[\\/](?!@ergopti[\\/])/;
// `node --test` starts each test file in a process of its own, and has no inspector itself.
const STARTS_TESTS = process.execArgv.includes('--test') && !process.env.NODE_TEST_CONTEXT;
// The compiler loads no source of ours to run, and takes minutes when it is recorded.
const COMPILER = /[\\/]node_modules[\\/]typescript[\\/]bin[\\/]/;
// Each writes a whole report, and a process may answer thousands of times.
const ANSWERS_RECORDED = 20;
let scripts = null;
let pages = 0;
// Playwright opens the page of `browser.newPage` through a context, recorded too.
const recorded = new Map();

/** Keeps a script's text once, under its digest, and returns the digest. */
function keepText(text) {
	const digest = createHash('sha256').update(text).digest('hex');
	const file = join(folder, 'texts', digest);
	if (existsSync(file)) return digest;
	mkdirSync(join(folder, 'texts'), { recursive: true });
	const draft = `${file}.${process.pid}-${threadId}`;
	writeFileSync(draft, text);
	// A check may have tightened its umask to nothing.
	chmodSync(draft, 0o600);
	renameSync(draft, file);
	return digest;
}

/** Opens the debugger of this thread, which names each script, those loaded later too. */
function listenToScripts() {
	const session = new inspector.Session();
	session.connect();
	const fresh = [];
	session.on('Debugger.scriptParsed', ({ params: { scriptId, url } }) => {
		if (!FOREIGN.test(url)) fresh.push(scriptId);
	});
	session.post('Debugger.enable');
	// The session stays open: closing the debugger drops the counts by block, and V8
	// would then report every branch of a function that ran as executed.
	return { session, fresh };
}

/** Writes which text each script of this thread had, those already written left out. */
function writeTexts() {
	scripts ||= listenToScripts();
	const lines = scripts.fresh.splice(0).map((scriptId) => {
		let source = '';
		scripts.session.post('Debugger.getScriptSource', { scriptId }, (error, answer) => {
			source = error ? '' : answer.scriptSource;
		});
		return `${scriptId}\t${keepText(source)}\n`;
	});
	appendFileSync(join(folder, `scripts-${process.pid}-${threadId}`), lines.join(''));
}

/**
 * Writes what a forked process executed before each of its first messages: its parent
 * may kill it once it has the answer, and V8 writes nothing for a process that is killed.
 */
function recordBeforeAnswers() {
	const send = process.send;
	let left = ANSWERS_RECORDED;
	process.send = function (...message) {
		if (left > 0) {
			left -= 1;
			writeTexts();
			// Its parent may kill it here too: the reader then knows why the report is cut.
			const mark = join(folder, `writing-${process.pid}-${threadId}`);
			writeFileSync(mark, '');
			v8.takeCoverage();
			unlinkSync(mark);
		}
		return Reflect.apply(send, this, message);
	};
}

/** Writes what one page executed, in the shape V8 gives a process. */
async function writePage(page) {
	const entries = await page.coverage.stopJSCoverage();
	const result = entries
		.filter(({ source, url }) => source && !FOREIGN.test(url))
		.map(({ source, url, functions }) => ({ url, text: keepText(source), functions }));
	pages += 1;
	writeFileSync(
		join(folder, `page-${process.pid}-${threadId}-${pages}.json`),
		JSON.stringify({ result })
	);
}

/** Records a page from now on, until the function returned is called. */
async function recordPage(page) {
	if (recorded.has(page)) return recorded.get(page);
	await page.coverage.startJSCoverage({ resetOnNavigation: false, reportAnonymousScripts: true });
	let written = null;
	const finish = () => (written ||= page.isClosed() ? Promise.resolve() : writePage(page));
	const close = page.close.bind(page);
	page.close = async (...options) => {
		await finish();
		return close(...options);
	};
	recorded.set(page, finish);
	return finish;
}

/** Records every page a context opens itself, and reads them before it closes. */
function recordContext(context) {
	const finishes = [];
	const open = context.newPage.bind(context);
	context.newPage = async (...options) => {
		const page = await open(...options);
		finishes.push(await recordPage(page));
		return page;
	};
	const finish = () => Promise.all(finishes.map((end) => end()));
	const close = context.close.bind(context);
	context.close = async (...options) => {
		await finish();
		return close(...options);
	};
	return finish;
}

/** Records every context of a browser. */
function recordBrowser(browser) {
	const finishes = [];
	const open = browser.newContext.bind(browser);
	browser.newContext = async (...options) => {
		const context = await open(...options);
		finishes.push(recordContext(context));
		return context;
	};
	const openPage = browser.newPage.bind(browser);
	browser.newPage = async (...options) => {
		const page = await openPage(...options);
		finishes.push(await recordPage(page));
		return page;
	};
	const close = browser.close.bind(browser);
	browser.close = async (...options) => {
		await Promise.all(finishes.map((end) => end()));
		return close(...options);
	};
	return browser;
}

/** Says when a check stops because this host has no such browser. */
function noteAbsent(engine) {
	const launch = engine.launch.bind(engine);
	engine.launch = (...options) => {
		const own = options[0]?.executablePath || options[0]?.channel;
		if (!own && !existsSync(engine.executablePath()))
			writeFileSync(join(folder, 'absent-browser'), engine.name());
		return launch(...options);
	};
}

/** Makes the browsers Playwright starts recorded ones; only Chromium can report. */
function recordPlaywright(playwright) {
	const { chromium, firefox, webkit } = playwright;
	if (!chromium || chromium.recorded) return;
	chromium.recorded = true;
	for (const engine of [firefox, webkit]) noteAbsent(engine);
	const launch = chromium.launch.bind(chromium);
	chromium.launch = async (...options) => recordBrowser(await launch(...options));
	const persistent = chromium.launchPersistentContext.bind(chromium);
	chromium.launchPersistentContext = async (...options) => {
		const context = await persistent(...options);
		recordContext(context);
		return context;
	};
}

/** Vite as a module that builds with a map what it does not write. */
const vite = (address) => `export * from ${JSON.stringify(address)};
import { build as own } from ${JSON.stringify(address)};
export const build = (given = {}) =>
	own(given.build?.write === false ? { ...given, build: { ...given.build, sourcemap: 'inline' } } : given);`;
/** The CommonJS file of Playwright beside the module an import found. */
const playwrightOf = (url) => join(path.dirname(fileURLToPath(url)), 'index.js');
/**
 * Writes that module where the reports are. A file, not a hook that gives its text:
 * with such a hook Node loads the CommonJS an import asks for in its own way, which
 * cannot require an ES module, and a green check would turn red.
 */
function viteModule(address) {
	const file = join(folder, `vite-${process.pid}-${threadId}.mjs`);
	writeFileSync(file, vite(address));
	return pathToFileURL(file).href;
}

/** Puts that module in the place of Vite for those that import it, and records Playwright. */
function recordImports() {
	Module.registerHooks({
		resolve(specifier, context, next) {
			const found = next(specifier, context);
			// An import of Playwright takes the instance that is loaded, and recorded, here.
			if (specifier === 'playwright')
				recordPlaywright(Module.createRequire(__filename)(playwrightOf(found.url)));
			if (specifier !== 'vite') return found;
			return { url: viteModule(found.url), format: 'module', shortCircuit: true };
		}
	});
}

if (folder && COMPILER.test(process.argv[1] || '')) v8.stopCoverage();
else if (folder) {
	recordImports();
	if (!STARTS_TESTS) process.on('exit', writeTexts);
	if (process.send && !STARTS_TESTS) recordBeforeAnswers();
	const load = Module._load;
	Module._load = function (request, ...rest) {
		const loaded = load.call(this, request, ...rest);
		if (request === 'playwright' || request === 'playwright-core') recordPlaywright(loaded);
		return loaded;
	};
}
