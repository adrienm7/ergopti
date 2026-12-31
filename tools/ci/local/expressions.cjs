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

const LITERALS = { true: true, false: false, null: null };

const COMPARISONS = {
	'==': isEqual,
	'!=': (a, b) => !isEqual(a, b),
	'<': (a, b) => numberOf(a) < numberOf(b),
	'<=': (a, b) => numberOf(a) <= numberOf(b),
	'>': (a, b) => numberOf(a) > numberOf(b),
	'>=': (a, b) => numberOf(a) >= numberOf(b)
};

/**
 * Reads the value of one expression, a method for each level of precedence. Both sides of
 * an operator are read whatever the first gives: the language has no side effect.
 */
class Reader {
	constructor(source, contexts, functions) {
		this.source = source;
		this.contexts = contexts;
		this.functions = { ...FUNCTIONS, ...functions };
		this.tokens = tokensOf(source);
		this.at = 0;
	}

	/** The kind of the next token. */
	get next() {
		return this.tokens[this.at]?.kind;
	}

	/** Takes the next token, which must be of this kind. */
	take(kind) {
		if (this.next !== kind) throw new Error(`Expected ${kind} in: ${this.source}`);
		return this.tokens[this.at++].value;
	}

	/** Whether the next token was of this kind, and is now taken. */
	skip(kind) {
		if (this.next !== kind) return false;
		this.at++;
		return true;
	}

	whole() {
		const value = this.either();
		if (this.at !== this.tokens.length)
			throw new Error(`Unexpected text after the expression: ${this.source}`);
		return value;
	}

	either() {
		let value = this.both();
		while (this.skip('||')) {
			const next = this.both();
			value = isTrue(value) ? value : next;
		}
		return value;
	}

	both() {
		let value = this.compared();
		while (this.skip('&&')) {
			const next = this.compared();
			value = isTrue(value) ? next : value;
		}
		return value;
	}

	compared() {
		let value = this.unary();
		while (this.next in COMPARISONS) {
			const compare = COMPARISONS[this.take(this.next)];
			value = compare(value, this.unary());
		}
		return value;
	}

	unary() {
		return this.skip('!') ? !isTrue(this.unary()) : this.reached();
	}

	/** A value and the members read from it. */
	reached() {
		let value = this.primary();
		for (;;) {
			if (this.skip('.')) {
				if (this.next === '*')
					throw new Error(`An object filter is not supported by ci:local: ${this.source}`);
				value = member(value, this.take('name'));
			} else if (this.skip('[')) {
				value = member(value, this.either());
				this.take(']');
			} else return value;
		}
	}

	primary() {
		if (this.skip('(')) {
			const value = this.either();
			this.take(')');
			return value;
		}
		if (this.next === 'value') return this.take('value');
		const name = this.take('name');
		if (this.next === '(') return this.call(name);
		return Object.hasOwn(LITERALS, name) ? LITERALS[name] : member(this.contexts, name);
	}

	call(name) {
		const run = this.functions[name.toLowerCase()];
		if (!run) throw new Error(`Unknown function ${name} in: ${this.source}`);
		const values = [];
		this.take('(');
		while (this.next !== ')') {
			values.push(this.either());
			if (!this.skip(',') && this.next !== ')')
				throw new Error(`Expected , or ) in: ${this.source}`);
		}
		this.take(')');
		return run(...values);
	}
}

/**
 * The value of an expression.
 * @param {string} source The expression, without its `${{ }}`.
 * @param {Record<string, unknown>} contexts github, env, matrix, needs and so on.
 * @param {Record<string, Function>} [functions] Functions by lower-case name, beside the language's.
 * @returns {unknown}
 */
function evaluate(source, contexts, functions = {}) {
	return new Reader(source, contexts, functions).whole();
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
