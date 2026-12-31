// tools/test/lib/ahk-passed-functions.cjs

/**
 * ==============================================================================
 * MODULE: AutoHotkey Functions Passed As Values
 * DESCRIPTION:
 * AutoHotkey refuses at load a direct call with a wrong number of arguments, but
 * only when it runs for a function received as a value (« MoveFn.Call(A, B, true) »).
 * This replay counts what each parameter is called with, and compares it with what
 * the functions given there accept.
 *
 * FEATURES & RATIONALE:
 * 1. What a parameter receives follows it through the functions it is handed on to,
 *    with the arguments bound on the way.
 * 2. Only what is certain is judged: a parameter written again in its function and a
 *    call that spreads an array are left out.
 * 3. A receiver may choose how many arguments it gives from another parameter: a
 *    function is wrong when it accepts none of the counts.
 * 4. It cannot see a function kept in a map, in a property or in a variable.
 * ==============================================================================
 */

'use strict';

const { mask } = require('./ahk-local-same-as-global.cjs');

const CLOSING = { '(': ')', '[': ']', '{': '}' };

/**
 * Returns the offset of the bracket closing the one at `open`, or -1.
 * @param {string} code Masked source.
 * @param {number} open Offset of the opening bracket.
 * @returns {number}
 */
function matchBracket(code, open) {
	const stack = [];
	for (let at = open; at < code.length; at++) {
		if (CLOSING[code[at]]) stack.push(CLOSING[code[at]]);
		else if (code[at] === stack.at(-1)) {
			stack.pop();
			if (!stack.length) return at;
		}
	}
	return -1;
}

/**
 * Splits a list at its own commas.
 * @param {string} list Text between two brackets.
 * @returns {string[]} The trimmed items; none for an empty list.
 */
function items(list) {
	if (!list.trim()) return [];
	const found = [];
	let start = 0;
	for (let at = 0; at <= list.length; at++) {
		if (CLOSING[list[at]]) {
			const close = matchBracket(list, at);
			if (close === -1) return found;
			at = close;
		} else if (at === list.length || list[at] === ',') {
			found.push(list.slice(start, at).trim());
			start = at + 1;
		}
	}
	return found;
}

/**
 * Reads a parameter list.
 * @param {string} list Text between the parentheses.
 * @returns {{ names: string[], min: number, max: number }}
 */
function parameters(list) {
	const all = items(list);
	const fixed = all.filter((item) => !item.endsWith('*'));
	return {
		names: fixed.map((item) => (/^&?\s*(\w+)/.exec(item) ?? ['', ''])[1].toLowerCase()),
		min: fixed.filter((item) => !/:=|\?$/.test(item)).length,
		max: fixed.length < all.length ? Infinity : fixed.length
	};
}

/**
 * Reads the value given for a parameter: a function by its name or an arrow, and the
 * arguments bound to it.
 * @param {string} text One argument.
 * @returns {{ name?: string, arrow?: object, bound: string[] }|null}
 */
function functionValue(text) {
	const named = /^(\w+)(?:\.Bind(?=\())?/i.exec(text);
	if (named && named[0] === text) return { name: text.toLowerCase(), bound: [] };
	if (named && named[0] !== named[1]) {
		const close = matchBracket(text, named[0].length);
		if (close !== text.length - 1) return null;
		const bound = items(text.slice(named[0].length + 1, close));
		if (bound.some((item) => item.endsWith('*'))) return null;
		return { name: named[1].toLowerCase(), bound };
	}
	if (text[0] !== '(') return null;
	const close = matchBracket(text, 0);
	if (close === -1 || !/^\s*=>/.test(text.slice(close + 1))) return null;
	return { arrow: parameters(text.slice(1, close)), bound: [] };
}

/**
 * How many arguments a function gets when its bound value is called with `count`:
 * the call fills the holes left by Bind first.
 * @param {string[]} bound The bound arguments.
 * @param {number} count The arguments of the call.
 * @returns {number}
 */
function received(bound, count) {
	return bound.length + Math.max(0, count - bound.filter((item) => !item).length);
}

/**
 * Finds the calls of a text.
 * @param {string} code Masked source.
 * @param {RegExp} pattern Global pattern ending on the opening parenthesis.
 * @returns {{ name: string, args: string[], at: number }[]}
 */
function calls(code, pattern) {
	const found = [];
	for (const match of code.matchAll(pattern)) {
		const open = match.index + match[0].length - 1;
		const close = matchBracket(code, open);
		if (close !== -1)
			found.push({
				name: match[1].toLowerCase(),
				args: items(code.slice(open + 1, close)),
				at: match.index
			});
	}
	return found;
}

const spreads = (args) => args.some((item) => item.endsWith('*'));

/**
 * Finds the functions of a file that every file can name.
 * @param {string} file Path to report.
 * @param {string} source AutoHotkey v2 source.
 * @returns {{ functions: object[], uses: object[] }} The functions, and every call that
 *   gives a value a function could be.
 */
function readFile(file, source) {
	const code = mask(source);
	const functions = [];
	for (const match of code.matchAll(/^(\w+)\(/gm)) {
		const open = match.index + match[0].length - 1;
		const close = matchBracket(code, open);
		const after = close === -1 ? null : /^\s*(\{|=>)/.exec(code.slice(close + 1, close + 200));
		if (!after) continue;
		const start = close + after[0].length;
		const lineEnd = code.indexOf('\n', start);
		const end = after[1] === '{' ? matchBracket(code, start) : lineEnd;
		functions.push({
			file,
			name: match[1].toLowerCase(),
			spelled: match[1],
			...parameters(code.slice(open + 1, close)),
			start,
			end: end === -1 ? code.length : end
		});
	}
	const line = (at) => code.slice(0, at).split('\n').length;
	const owner = (at) => functions.find((item) => item.start <= at && at <= item.end);
	const uses = [];
	for (const call of calls(code, /(?<![\w.])(\w+)\(/g)) {
		if (spreads(call.args)) continue;
		call.args.forEach((text, position) => {
			const value = functionValue(text);
			if (value)
				uses.push({ to: call.name, position, value, file, at: call.at, owner: owner(call.at) });
		});
	}
	for (const item of functions) {
		const body = code.slice(item.start, item.end);
		item.calls = calls(body, /(?<![\w.])(\w+)\.Call\(/gi)
			.filter((call) => item.names.includes(call.name) && !spreads(call.args))
			.map((call) => ({
				position: item.names.indexOf(call.name),
				count: call.args.length,
				from: `${file}:${line(item.start + call.at)}`
			}));
		// Any local wins over a function of the same name.
		item.written = new Set(
			[...body.matchAll(/(?<![\w.])(\w+)\s*:=|(?<![\w.&])&(\w+)|\bfor\s+(\w+)(?:\s*,\s*(\w+))?/gi)]
				.flatMap((match) => match.slice(1))
				.filter(Boolean)
				.map((name) => name.toLowerCase())
		);
	}
	for (const use of uses) use.line = () => line(use.at);
	return { functions, uses };
}

const slot = (name, position) => `${name} ${position}`;
const isParameter = (use) => use.owner?.names.includes(use.value.name) ?? false;
const isWritten = (use) => use.owner?.written.has(use.value.name) ?? false;

/**
 * Counts what each parameter is called with, through the functions it is handed to.
 * @param {Map<string, object>} functions Every function by its name.
 * @param {object[]} uses The values given to these functions.
 * @returns {Map<string, Map<number, string>>} By parameter, each count and its place.
 */
function countsOf(functions, uses) {
	const counts = new Map();
	const note = (name, position, count, from) => {
		const known = counts.get(slot(name, position)) ?? new Map();
		counts.set(slot(name, position), known);
		if (known.has(count)) return false;
		known.set(count, from);
		return true;
	};
	for (const item of functions.values())
		for (const call of item.calls)
			if (!item.written.has(item.names[call.position]))
				note(item.name, call.position, call.count, call.from);
	const handedOn = uses.filter((use) => use.value.name && isParameter(use) && !isWritten(use));
	const handOn = (use) =>
		[...(counts.get(slot(use.to, use.position)) ?? [])].filter(([count, from]) =>
			note(
				use.owner.name,
				use.owner.names.indexOf(use.value.name),
				received(use.value.bound, count),
				from
			)
		).length;
	while (handedOn.filter(handOn).length);
	return counts;
}

/**
 * Finds the functions given as a value that refuse what they are then called with.
 * @param {{ path: string, source: string }[]} files Everything one driver loads.
 * @returns {{ wrong: string[], judged: number }} The faults, and the values judged.
 */
function wrongCalls(files) {
	const read = files.map((file) => readFile(file.path, file.source));
	const functions = new Map(
		read.flatMap((file) => file.functions).map((item) => [item.name, item])
	);
	const uses = read.flatMap((file) => file.uses).filter((use) => functions.has(use.to));
	const counts = countsOf(functions, uses);
	const judged = uses
		.filter((use) => use.value.arrow || (!isParameter(use) && !isWritten(use)))
		.map((use) => ({
			use,
			given: use.value.arrow ?? functions.get(use.value.name),
			called: [...(counts.get(slot(use.to, use.position)) ?? [])].map(([count, from]) => ({
				total: received(use.value.bound, count),
				from
			}))
		}))
		.filter(({ given, called }) => given && called.length);
	const wrong = judged
		.filter(({ given, called }) =>
			called.every(({ total }) => total < given.min || total > given.max)
		)
		.map(
			({ use, given, called: [first] }) =>
				`${use.file}:${use.line()} gives ${given.spelled ?? 'an arrow'} to ` +
				`${functions.get(use.to).spelled}, which calls it with ${first.total} argument(s) ` +
				`(${first.from}); it takes ${given.min}` +
				(given.max === given.min ? '' : ` to ${given.max}`)
		);
	return { wrong, judged: judged.length };
}

module.exports = { wrongCalls };
