// tools/test/lib/comparer-dom-selectors.cjs

/**
 * ==============================================================================
 * MODULE: Selectors of the Comparer's Test DOM
 * DESCRIPTION:
 * The selectors the page queries. A form it does not know throws, so a query
 * can never silently match nothing.
 * ==============================================================================
 */

'use strict';

const cache = new Map();

const COMPARE = {
	'=': (value, wanted) => value === wanted,
	'*=': (value, wanted) => value.includes(wanted),
	'^=': (value, wanted) => value.startsWith(wanted),
	'$=': (value, wanted) => value.endsWith(wanted),
	'~=': (value, wanted) => value.split(/\s+/).includes(wanted)
};

const PSEUDO = {
	checked: (e) => (e.localName === 'option' ? e.selected : e.checked === true),
	scope: (e, scope) => e === scope,
	focus: (e) => e.ownerDocument.activeElement === e,
	'focus-visible': (e) => e.ownerDocument.activeElement === e,
	disabled: (e) => e.disabled === true
};

/** A read position in a selector. */
class Reader {
	constructor(source) {
		this.source = source;
		this.at = 0;
	}

	peek() {
		return this.source[this.at];
	}

	take() {
		return this.source[this.at++];
	}

	fail() {
		throw new Error(`comparer-dom: unsupported selector ${this.source}`);
	}

	expect(character) {
		if (this.take() !== character) this.fail();
	}

	space() {
		const start = this.at;
		while (/\s/.test(this.peek() || '')) this.at++;
		return this.at > start;
	}

	/** An escaped character of an identifier (CSS.escape writes them). */
	escaped() {
		const hex = /^[0-9a-f]{1,6} ?/i.exec(this.source.slice(this.at + 1));
		const out = hex ? String.fromCodePoint(parseInt(hex[0], 16)) : this.source[this.at + 1];
		this.at += 1 + (hex ? hex[0].length : 1);
		return out;
	}

	ident() {
		let out = '';
		while (this.at < this.source.length) {
			if (this.peek() === '\\') out += this.escaped();
			else if (/[\w\-\u0080-\uffff]/.test(this.peek())) out += this.take();
			else break;
		}
		return out || this.fail();
	}

	quoted() {
		const quote = this.peek();
		if (quote !== '"' && quote !== "'") return this.ident();
		this.at++;
		let value = '';
		while (this.at < this.source.length && this.peek() !== quote) {
			if (this.peek() === '\\') this.at++;
			value += this.take();
		}
		this.at++;
		return value;
	}
}

/** `[name]` or `[name op value]`, the opening bracket already read. */
function attributeTest(reader) {
	reader.space();
	const name = reader.ident();
	reader.space();
	if (reader.peek() === ']') {
		reader.at++;
		return (e) => e.hasAttribute(name);
	}
	const op = reader.peek() === '=' ? '=' : reader.source.slice(reader.at, reader.at + 2);
	const compare = COMPARE[op] || reader.fail();
	reader.at += op.length;
	reader.space();
	const wanted = reader.quoted();
	reader.space();
	reader.expect(']');
	return (e) => e.hasAttribute(name) && compare(e.getAttribute(name), wanted);
}

/** A pseudo-class, the colon already read. */
function pseudoTest(reader) {
	const name = reader.ident();
	if (name !== 'not') return PSEUDO[name] || reader.fail();
	reader.expect('(');
	reader.space();
	const inner = compound(reader);
	reader.space();
	reader.expect(')');
	return (e, scope) => !inner(e, scope);
}

const SIMPLE = {
	'*': () => () => true,
	'#': (reader) => {
		const id = reader.ident();
		return (e) => e.getAttribute('id') === id;
	},
	'.': (reader) => {
		const name = reader.ident();
		return (e) => e.classList.contains(name);
	},
	'[': attributeTest,
	':': pseudoTest
};

/** One compound selector: every simple selector written without a space. */
function compound(reader) {
	const tests = [];
	for (;;) {
		const c = reader.peek();
		if (SIMPLE[c]) {
			reader.at++;
			tests.push(SIMPLE[c](reader));
		} else if (/[a-z]/i.test(c || '')) {
			const tag = reader.ident().toLowerCase();
			tests.push((e) => e.localName.toLowerCase() === tag);
		} else break;
	}
	if (tests.length === 0) reader.fail();
	return (e, scope) => tests.every((test) => test(e, scope));
}

/** A chain of [combinator, compound] pairs, up to a comma or the end. */
function complex(reader) {
	const parts = [[null, compound(reader)]];
	for (;;) {
		const spaced = reader.space();
		const c = reader.peek();
		if (c === undefined || c === ',') return parts;
		if (c === '>' || c === '+' || c === '~') {
			reader.at++;
			reader.space();
			parts.push([c, compound(reader)]);
		} else if (spaced) parts.push([' ', compound(reader)]);
		else reader.fail();
	}
}

/** Splits a selector list into its complex selectors. */
function parseSelector(source) {
	if (cache.has(source)) return cache.get(source);
	const reader = new Reader(source);
	const list = [];
	for (;;) {
		reader.space();
		list.push(complex(reader));
		if (reader.peek() !== ',') break;
		reader.at++;
	}
	cache.set(source, list);
	return list;
}

function matchesParts(element, parts, index, scope) {
	const [combinator, test] = parts[index];
	if (!test(element, scope)) return false;
	if (index === 0) return true;
	if (combinator === '>') {
		const parent = element.parentElement;
		return Boolean(parent) && matchesParts(parent, parts, index - 1, scope);
	}
	if (combinator === ' ') {
		for (let node = element.parentElement; node; node = node.parentElement)
			if (matchesParts(node, parts, index - 1, scope)) return true;
		return false;
	}
	for (let node = element.previousElementSibling; node; node = node.previousElementSibling) {
		if (matchesParts(node, parts, index - 1, scope)) return true;
		if (combinator === '+') return false;
	}
	return false;
}

const matchesSelector = (element, source, scope) =>
	parseSelector(source).some((parts) => matchesParts(element, parts, parts.length - 1, scope));

module.exports = { matchesSelector };
