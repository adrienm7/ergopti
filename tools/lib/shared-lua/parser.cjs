// tools/lib/shared-lua/parser.cjs

/**
 * ==============================================================================
 * MODULE: Shared Lua, Syntax
 * DESCRIPTION:
 * Reads a module of the small Lua into its records, constants and functions, or
 * refuses it with the line. The subset is what every target says the same way:
 * no metatable, no function value, no multiple assignment, no pairs().
 * ==============================================================================
 */

'use strict';

const { Refused, tokens } = require('./lexer.cjs');
const { VOID, parseType } = require('./types.cjs');

/** Binary operators, the loosest first. */
const LEVELS = [['or'], ['and'], ['<', '>', '<=', '>=', '==', '~='], ['..'], ['+', '-'], ['*']];

/**
 * Reads the annotations before a declaration.
 * @param {(string|null)[]} notes Their lines, dashes removed; null for a blank line.
 * @returns {{text: string[], params: {name: string, type: object, text: string}[], returns: object, returnsText: string, records: object}} What they say.
 */
function readNotes(notes) {
	const out = { text: [], params: [], returns: VOID, returnsText: '', records: {} };
	let record = null;
	for (const note of notes) {
		if (note === null) {
			out.text = [];
			continue;
		}
		const [tag] = note.split(' ', 1);
		const [, first, type, text] =
			/^@\w+ (?:(\w+) (?=\S))?((?:map<string, )*\S+)(?: (.*))?$/.exec(note) ?? [];
		if (tag === '@class') {
			record = [];
			out.records[note.slice(7)] = record;
		} else if (tag === '@field') record.push({ name: first, type: parseType(type) });
		else if (tag === '@param')
			out.params.push({ name: first, type: parseType(type), text: text ?? '' });
		else if (tag === '@return') {
			const [, result, says] = /^@return ((?:map<string, )*\S+)(?: (.*))?$/.exec(note);
			out.returns = parseType(result);
			out.returnsText = says ?? '';
		} else if (note) out.text.push(note);
	}
	return out;
}

/** Reads one module. */
class Parser {
	/** @param {string} source Lua. */
	constructor(source) {
		this.tokens = tokens(source);
		this.at = 0;
		this.module = { records: {}, uses: {}, constants: [], functions: [] };
	}

	get next() {
		return this.tokens[this.at];
	}

	is(value) {
		return this.next.value === value && this.next.kind !== 'text';
	}

	take() {
		return this.tokens[this.at++];
	}

	/** Takes a token when it is there. */
	skip(value) {
		if (!this.is(value)) return false;
		this.at++;
		return true;
	}

	refuse(message) {
		throw new Refused(message, this.next.line);
	}

	expect(value) {
		if (!this.is(value)) this.refuse(`« ${value} » is expected, not « ${this.next.value} »`);
		return this.take();
	}

	name() {
		if (this.next.kind !== 'name') this.refuse(`a name is expected, not « ${this.next.value} »`);
		return this.take().value;
	}

	/** Names between parentheses, or values when `read` reads one. */
	between(open, close, read) {
		const out = [];
		this.expect(open);
		while (!this.skip(close)) {
			out.push(read());
			if (!this.is(close)) this.expect(',');
		}
		return out;
	}

	// ======= Expressions =======

	expression(level = 0) {
		if (level === LEVELS.length) return this.unary();
		let left = this.expression(level + 1);
		while (LEVELS[level].some((sign) => this.is(sign))) {
			const { value, line } = this.take();
			left = { is: 'binary', sign: value, left, right: this.expression(level + 1), line };
		}
		return left;
	}

	unary() {
		const { value, line } = this.next;
		if (!['not', '#'].some((sign) => this.is(sign))) return this.suffixed();
		this.take();
		return { is: 'unary', sign: value, of: this.unary(), line };
	}

	primary() {
		const { kind, value, line } = this.next;
		if (this.is('(')) {
			this.take();
			const of = this.expression();
			this.expect(')');
			return { is: 'group', of, line };
		}
		if (this.is('{')) {
			const fields = this.between('{', '}', () => {
				const name = this.name();
				this.expect('=');
				return { name, value: this.expression() };
			});
			return { is: 'table', fields, line };
		}
		if (kind === 'name') return { is: 'name', name: this.name(), line };
		if (kind === 'number' || kind === 'text' || ['nil', 'true', 'false'].includes(value)) {
			this.take();
			const is = kind === 'keyword' ? (value === 'nil' ? 'nil' : 'boolean') : kind;
			return { is, value: kind === 'text' ? JSON.parse(value) : value, line };
		}
		return this.refuse(`a value is expected, not « ${value} »`);
	}

	suffixed() {
		let out = this.primary();
		for (;;) {
			const { line } = this.next;
			if (this.skip('.')) out = { is: 'field', of: out, name: this.name(), line };
			else if (this.skip('[')) {
				out = { is: 'entry', of: out, key: this.expression(), line };
				this.expect(']');
			} else if (this.is('(')) {
				const values = this.between('(', ')', () => this.expression());
				out = { is: 'call', of: out, values, line };
			} else return out;
		}
	}

	// ======= Statements =======

	/** The statements up to one of the words, which is left there. */
	block(...ends) {
		const out = [];
		while (!ends.some((end) => this.is(end))) {
			if (this.next.kind === 'end') this.refuse('a block is not closed');
			out.push(this.statement());
		}
		return out;
	}

	/** A block and its « end ». */
	body() {
		const out = this.block('end');
		this.take();
		return out;
	}

	statement() {
		const { line } = this.next;
		if (this.skip('local')) return { ...this.local(), line };
		if (this.skip('if')) return { ...this.condition(), line };
		if (this.skip('for')) return { ...this.loop(), line };
		if (this.skip('break')) return { is: 'break', line };
		if (this.skip('while')) {
			const test = this.expression();
			this.expect('do');
			return { is: 'while', test, body: this.body(), line };
		}
		if (this.skip('return')) {
			const bare = ['end', 'else', 'elseif'].some((word) => this.is(word));
			return { is: 'return', value: bare ? null : this.expression(), line };
		}
		const to = this.suffixed();
		if (this.skip('=')) return { is: 'set', to, value: this.expression(), line };
		if (to.is !== 'call') this.refuse('a statement is expected');
		return { is: 'call', call: to, line };
	}

	local() {
		const name = this.name();
		this.expect('=');
		const value = this.expression();
		const { type } = this.tokens[this.at - 1];
		return { is: 'local', name, value, type: type ? parseType(type) : undefined };
	}

	condition() {
		const arms = [];
		do {
			const test = this.expression();
			this.expect('then');
			arms.push({ test, body: this.block('elseif', 'else', 'end') });
		} while (this.skip('elseif'));
		const otherwise = this.skip('else') ? this.block('end') : null;
		this.expect('end');
		return { is: 'if', arms, otherwise };
	}

	loop() {
		const name = this.name();
		if (this.skip('=')) {
			const from = this.expression();
			this.expect(',');
			const to = this.expression();
			this.expect('do');
			return { is: 'count', name, from, to, body: this.body() };
		}
		if (name !== '_') this.refuse('the place of an item is written « _ »');
		this.expect(',');
		const item = this.name();
		this.expect('in');
		if (this.name() !== 'ipairs') this.refuse('only ipairs() is walked: pairs() has no order');
		this.expect('(');
		const list = this.expression();
		this.expect(')');
		this.expect('do');
		return { is: 'each', name: item, list, body: this.body() };
	}

	// ======= Module =======

	/** « local M = {} », « local Host = require(…) », another module of the small Lua or a constant. */
	declaration() {
		const name = this.name();
		this.expect('=');
		const value = this.expression();
		if (name === 'M' || name === 'Host') return;
		if (value.is === 'call' && value.of.name === 'require') {
			this.module.uses[name] = value.values[0].value;
			return;
		}
		if (value.is !== 'number' && value.is !== 'text')
			throw new Refused('a constant is a number or a text', value.line);
		this.module.constants.push({ name, value });
	}

	/** « function M.name(…) » or, seen by this module alone, « local function name(…) ». */
	function(notes, isPrivate) {
		const { line } = this.expect('function');
		const first = this.name();
		if (!isPrivate && first !== 'M') this.refuse('a function is local or belongs to M');
		if (!isPrivate) this.expect('.');
		const name = isPrivate ? first : this.name();
		const names = this.between('(', ')', () => this.name());
		if (names.join() !== notes.params.map((param) => param.name).join())
			throw new Refused(`${name}: its @param lines do not name its parameters`, line);
		this.module.functions.push({ name, isPrivate, ...notes, body: this.body(), line });
	}

	read() {
		for (;;) {
			const notes = readNotes(this.next.notes);
			Object.assign(this.module.records, notes.records);
			const isLocal = this.skip('local');
			if (this.is('function')) this.function(notes, isLocal);
			else if (isLocal) this.declaration();
			else if (this.skip('return')) {
				this.name();
				return this.module;
			} else this.refuse('a declaration is expected');
		}
	}
}

/**
 * @param {string} source A module of the small Lua.
 * @returns {{records: object, uses: Record<string, string>, constants: object[], functions: object[]}} Its content.
 */
const parse = (source) => new Parser(source).read();

/**
 * The signatures of a module whose bodies may be any Lua: what a host provides.
 * @param {string} source Lua.
 * @returns {Map<string, {params: object[], returns: object}>} Each function of M.
 */
function signatures(source) {
	const out = new Map();
	let notes = [];
	for (const line of source.split('\n')) {
		const name = /^function M\.(\w+)\(/.exec(line)?.[1];
		if (name) out.set(name, readNotes(notes));
		notes = line.startsWith('---') ? [...notes, line.slice(3).trim()] : [];
	}
	return out;
}

module.exports = { parse, signatures };
