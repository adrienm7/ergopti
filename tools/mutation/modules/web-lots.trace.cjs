// tools/mutation/modules/web-lots.trace.cjs

/**
 * ==============================================================================
 * MODULE: Source Trace of the Web Lot Measure
 * DESCRIPTION:
 * Preloaded in a check while web-lots.measure.cjs finds which checks execute a
 * page script. It writes each mutated source the process reads or loads, and
 * names every script evaluated with `vm` after its source file, so that the V8
 * coverage of the process can be read back.
 *
 * FEATURES & RATIONALE:
 * 1. Most page checks read a script and evaluate it without a file name: V8
 *    then reports it under an anonymous name and no coverage reaches its file.
 * 2. A script is recognized by its whole text, so a copy or a mount counts too.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { registerHooks } = require('node:module');
const { fileURLToPath } = require('node:url');

const { WEB_TRACE_TARGETS: list, WEB_TRACE_LOG: log } = process.env;

/** Index of the options argument after the code, for each evaluation function. */
const OPTIONS_AT = { runInContext: 1, runInNewContext: 1, runInThisContext: 0 };

if (list && log) {
	const targets = JSON.parse(fs.readFileSync(list, 'utf8'));
	const byText = new Map();
	for (const file of targets) byText.set(fs.readFileSync(file, 'utf8'), file);
	const seen = new Set();
	const read = fs.readFileSync;

	/** Writes a target this process touched, once. */
	const note = (text) => {
		const file = byText.get(text);
		if (!file || seen.has(file)) return;
		seen.add(file);
		fs.appendFileSync(log, `${file}\n`);
	};

	fs.readFileSync = function (...args) {
		const result = read.apply(this, args);
		if (/\.[cm]?js$/.test(String(args[0]))) note(String(result));
		return result;
	};
	const readPromise = fs.promises.readFile;
	fs.promises.readFile = async function (...args) {
		const result = await readPromise.apply(this, args);
		if (/\.[cm]?js$/.test(String(args[0]))) note(String(result));
		return result;
	};

	/** The options of an evaluation, with the source file as name when known. */
	const named = (code, options) => {
		const file = byText.get(code);
		if (!file) return options;
		note(code);
		const given = typeof options === 'object' && options ? options : {};
		return { ...given, filename: path.resolve(file) };
	};

	for (const [name, at] of Object.entries(OPTIONS_AT)) {
		const evaluate = vm[name];
		vm[name] = function (code, ...rest) {
			if (byText.has(code)) rest[at] = named(code, rest[at]);
			return evaluate.call(this, code, ...rest);
		};
	}
	vm.Script = class extends vm.Script {
		constructor(code, options) {
			super(code, named(code, options));
		}
	};

	registerHooks({
		load(url, context, next) {
			const loaded = next(url, context);
			if (url.startsWith('file:') && /\.[cm]?js$/.test(url)) note(read(fileURLToPath(url), 'utf8'));
			return loaded;
		}
	});
}
