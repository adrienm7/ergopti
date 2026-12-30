// tools/ci/local/expressions.cjs

/**
 * ==============================================================================
 * MODULE: Workflow Expressions
 * DESCRIPTION:
 * Evaluates the `${{ }}` expressions and the `if` conditions of the workflows as
 * GitHub documents them, so ci:local decides like the CI which job and which
 * step runs, instead of keeping its own list.
 *
 * FEATURES & RATIONALE:
 * 1. An unknown function, operator or token throws. A condition read wrong would
 *    skip a step and still look green.
 * 2. A name nothing defines is null, as on GitHub.
 * 3. A condition without a status function also requires success().
 * ==============================================================================
 */

'use strict';

const TOKEN =
	/\s*(?:('(?:[^']|'')*')|(-?(?:0x[0-9a-fA-F]+|\d+(?:\.\d+)?(?:e[+-]?\d+)?))|(&&|\|\||==|!=|<=|>=|[!<>()[\],.*])|([A-Za-z_][\w-]*))/y;
const STATUS_CALL = /\b(?:always|cancelled|failure|success)\s*\(/;

/**
 * The tokens of an expression.
 * @param {string} source The expression, without its `${{ }}`.
 * @returns {{kind: string, value: string|number}[]}
 */
function tokensOf(source) {
	const tokens = [];
	TOKEN.lastIndex = 0;
	while (source.slice(TOKEN.lastIndex).trim() !== '') {
		const at = TOKEN.lastIndex;
		const found = TOKEN.exec(source);
		if (!found) throw new Error(`Unreadable expression at "${source.slice(at)}": ${source}`);
		if (found[1] !== undefined)
			tokens.push({ kind: 'value', value: found[1].slice(1, -1).replaceAll("''", "'") });
		else if (found[2] !== undefined) tokens.push({ kind: 'value', value: Number(found[2]) });
		else if (found[3] !== undefined) tokens.push({ kind: found[3], value: found[3] });
		else tokens.push({ kind: 'name', value: found[4] });
	}
	return tokens;
}

/** The number GitHub compares a value of another type as. */
function numberOf(value) {
	if (value === null || value === undefined || value === '') return 0;
	if (typeof value === 'object') return NaN;
	return Number(value);
}

/** GitHub's loose equality: types are cast to numbers, and text ignores case. */
function isEqual(left, right) {
	const [a, b] = [left ?? null, right ?? null];
	if (typeof a === 'string' && typeof b === 'string') return a.toLowerCase() === b.toLowerCase();
	if (typeof a === typeof b && a !== null && b !== null) return a === b;
	return numberOf(a) === numberOf(b);
}

const isTrue = (value) => Boolean(value);

/**
 * A value as an interpolation prints it.
 * @param {unknown} value
 * @returns {string}
 */
function textOf(value) {
	if (value === null || value === undefined) return '';
	return typeof value === 'object' ? JSON.stringify(value) : String(value);
}

/** The functions of the language; the status functions and hashFiles come from the caller. */
const FUNCTIONS = {
	contains: (where, what) =>
		Array.isArray(where)
			? where.some((entry) => isEqual(entry, what))
			: textOf(where).toLowerCase().includes(textOf(what).toLowerCase()),
	startswith: (where, what) => textOf(where).toLowerCase().startsWith(textOf(what).toLowerCase()),
	endswith: (where, what) => textOf(where).toLowerCase().endsWith(textOf(what).toLowerCase()),
	format: (pattern, ...values) =>
		textOf(pattern).replace(/\{\{|\}\}|\{(\d+)\}/g, (all, index) =>
			index === undefined ? all[0] : textOf(values[Number(index)])
		),
	join: (values, separator = ',') =>
		Array.isArray(values) ? values.map(textOf).join(separator) : textOf(values),
	tojson: (value) => JSON.stringify(value ?? null, null, 2),
	fromjson: (text) => JSON.parse(textOf(text))
};

/** The member of a value, by a name whose case does not matter. */
function member(value, key) {
	if (value === null || value === undefined || typeof value !== 'object') return null;
	if (Array.isArray(value)) return value[numberOf(key)] ?? null;
	if (Object.hasOwn(value, key)) return value[key] ?? null;
	const wanted = String(key).toLowerCase();
	const own = Object.keys(value).find((name) => name.toLowerCase() === wanted);
	return own === undefined ? null : (value[own] ?? null);
}

/**
 * The value of an expression.
 * @param {string} source The expression, without its `${{ }}`.
 * @param {Record<string, unknown>} contexts github, env, matrix, needs and so on.
 * @param {Record<string, Function>} [functions] Functions by lower-case name, beside the language's.
 * @returns {unknown}
 */
function evaluate(source, contexts, functions = {}) {
	const tokens = tokensOf(source);
	let at = 0;
	const peek = () => tokens[at]?.kind;
	const take = (kind) => {
		if (peek() !== kind) throw new Error(`Expected ${kind} in: ${source}`);
		return tokens[at++].value;
	};
	const call = (name) => {
		const known = { ...FUNCTIONS, ...functions };
		const run = known[name.toLowerCase()];
		if (!run) throw new Error(`Unknown function ${name} in: ${source}`);
		const values = [];
		take('(');
		while (peek() !== ')') {
			values.push(either());
			if (peek() === ',') at++;
			else if (peek() !== ')') throw new Error(`Expected , or ) in: ${source}`);
		}
		take(')');
		return run(...values);
	};
	const literal = { true: true, false: false, null: null };
	const primary = () => {
		if (peek() === '(') {
			at++;
			const value = either();
			take(')');
			return value;
		}
		if (peek() === 'value') return take('value');
		const name = take('name');
		if (peek() === '(') return call(name);
		if (Object.hasOwn(literal, name)) return literal[name];
		return member(contexts, name);
	};
	const reached = () => {
		let value = primary();
		for (;;) {
			if (peek() === '.') {
				at++;
				if (peek() === '*')
					throw new Error(`An object filter is not supported by ci:local: ${source}`);
				value = member(value, take('name'));
			} else if (peek() === '[') {
				at++;
				value = member(value, either());
				take(']');
			} else return value;
		}
	};
	const unary = () => {
		if (peek() !== '!') return reached();
		at++;
		return !isTrue(unary());
	};
	const compare = {
		'==': isEqual,
		'!=': (a, b) => !isEqual(a, b),
		'<': (a, b) => numberOf(a) < numberOf(b),
		'<=': (a, b) => numberOf(a) <= numberOf(b),
		'>': (a, b) => numberOf(a) > numberOf(b),
		'>=': (a, b) => numberOf(a) >= numberOf(b)
	};
	const compared = () => {
		let value = unary();
		while (peek() in compare) {
			const operator = compare[tokens[at++].kind];
			value = operator(value, unary());
		}
		return value;
	};
	// Both sides are read whatever the first gives: the language has no side effect.
	const both = () => {
		let value = compared();
		while (peek() === '&&') {
			at++;
			const next = compared();
			value = isTrue(value) ? next : value;
		}
		return value;
	};
	function either() {
		let value = both();
		while (peek() === '||') {
			at++;
			const next = both();
			value = isTrue(value) ? value : next;
		}
		return value;
	}
	const value = either();
	if (at !== tokens.length) throw new Error(`Unexpected text after the expression: ${source}`);
	return value;
}

const INTERPOLATION = /\$\{\{((?:'(?:[^']|'')*'|[^'])*?)\}\}/g;

/**
 * A workflow value with its interpolations replaced, in depth. A text that is
 * one interpolation keeps the type of its value, as matrix and with need.
 * @param {unknown} value
 * @param {Record<string, unknown>} contexts
 * @param {Record<string, Function>} [functions]
 * @returns {unknown}
 */
function interpolate(value, contexts, functions = {}) {
	if (Array.isArray(value)) return value.map((entry) => interpolate(entry, contexts, functions));
	if (value && typeof value === 'object')
		return Object.fromEntries(
			Object.entries(value).map(([key, entry]) => [key, interpolate(entry, contexts, functions)])
		);
	if (typeof value !== 'string') return value;
	const whole = [...value.matchAll(INTERPOLATION)];
	if (whole.length === 1 && whole[0][0] === value.trim())
		return evaluate(whole[0][1], contexts, functions);
	return value.replace(INTERPOLATION, (_all, source) =>
		textOf(evaluate(source, contexts, functions))
	);
}

/**
 * Whether a job or a step runs.
 * @param {string|boolean|undefined} condition Its `if`.
 * @param {Record<string, unknown>} contexts
 * @param {Record<string, Function>} functions With the four status functions.
 * @returns {boolean}
 */
function holds(condition, contexts, functions) {
	if (condition === undefined) return functions.success();
	const text = String(condition).trim();
	const [whole] = [...text.matchAll(INTERPOLATION)];
	const source = whole && whole[0] === text ? whole[1] : text;
	const value = isTrue(evaluate(source, contexts, functions));
	return STATUS_CALL.test(source) ? value : value && functions.success();
}

module.exports = { evaluate, holds, interpolate, textOf };
