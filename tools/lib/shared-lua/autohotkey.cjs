// tools/lib/shared-lua/autohotkey.cjs

/**
 * ==============================================================================
 * MODULE: Shared Lua, In AutoHotkey
 * DESCRIPTION:
 * Writes a checked module as AutoHotkey v2 functions that share a prefix. A
 * record is an object, a list an Array, a map a Map (its keys tell capitals
 * apart, as in Lua), nil is 0, and what the language provides are functions of
 * another prefix, written by hand.
 * ==============================================================================
 */

'use strict';

/** Names a local variable cannot take: AutoHotkey does not tell capitals apart. */
const RESERVED = new Set(
	'array buffer class error false func global integer local loop map number object static string true'.split(
		' '
	)
);
const SIGNS = { and: '&&', or: '||', '..': '.', '~=': '!==' };

/** A Lua name in AutoHotkey. */
function pascal(name) {
	if (RESERVED.has(name)) throw new TypeError(`« ${name} » is a word of AutoHotkey`);
	return name.replace(/(?:^|_)(\w)/g, (_, letter) => letter.toUpperCase());
}

/** A text between quotes, with the escapes of AutoHotkey. */
function quoted(text) {
	const escapes = { '`': '``', '"': '`"', '\n': '`n', '\r': '`r', '\t': '`t' };
	return `"${text.replace(/[`"\n\r\t]/g, (char) => escapes[char])}"`;
}

/** A type as the driver's documentation names it. */
const typeName = ({ kind, optional }) =>
	({ integer: 'Integer', string: 'String', boolean: 'Boolean', list: 'Array', map: 'Map' })[kind] ??
	(optional ? 'Object|Integer' : 'Object');

/** Writes one module. */
class AutoHotkeyWriter {
	constructor(module, { prefix, host, uses = {} }) {
		this.module = module;
		this.prefix = prefix;
		this.uses = { ...uses, Host: host };
		this.lines = [];
		this.depth = 0;
	}

	line(text) {
		this.lines.push(text && '\t'.repeat(this.depth) + text);
	}

	/** A line that opens a block, what is in it, and its end. */
	braces(opening, inside) {
		this.line(`${opening} {`);
		this.depth++;
		inside();
		this.depth--;
		this.line('}');
	}

	// ======= Values =======

	value(node) {
		const write = {
			number: () => node.value,
			boolean: () => node.value,
			nil: () => '0',
			text: () => quoted(node.value),
			name: () => (/^[A-Z]/.test(node.name) ? this.constant(node.name) : pascal(node.name)),
			group: () => `(${this.value(node.of)})`,
			field: () => `${this.value(node.of)}.${pascal(node.name)}`,
			entry: () => `${this.value(node.of)}.Get(${this.value(node.key)}, 0)`,
			unary: () =>
				node.sign === '#' ? `${this.value(node.of)}.Length` : `!${this.value(node.of)}`,
			table: () => this.table(node),
			binary: () => this.binary(node),
			call: () => this.call(node)
		};
		return write[node.is]();
	}

	constant(name) {
		return `${this.prefix.toUpperCase()}_${name}`;
	}

	table({ type, fields }) {
		if (type.kind === 'list') return '[]';
		if (type.kind === 'map') return 'Map()';
		const pairs = fields.map(({ name, value }) => `${pascal(name)}: ${this.value(value)}`);
		return `{ ${pairs.join(', ')} }`;
	}

	binary({ sign, left, right }) {
		if (right.is === 'nil') return `${sign === '==' ? '!' : ''}IsObject(${this.value(left)})`;
		return `${this.value(left)} ${SIGNS[sign] ?? sign} ${this.value(right)}`;
	}

	call({ of, values }) {
		const own = of.of ? this.prefix : `_${this.prefix}`;
		const prefix = this.uses[of.of?.name] ?? own;
		const list = values.map((value) => this.value(value)).join(', ');
		return `${prefix}_${pascal(of.name)}(${list})`;
	}

	// ======= Statements =======

	block(statements) {
		for (const statement of statements) this[`${statement.is}Statement`](statement);
	}

	localStatement({ name, value }) {
		this.line(`${pascal(name)} := ${this.value(value)}`);
	}

	setStatement({ to, value, removes }) {
		if (to.is !== 'entry') return this.line(`${this.value(to)} := ${this.value(value)}`);
		const [map, key] = [this.value(to.of), this.value(to.key)];
		return this.line(removes ? `${map}.Delete(${key})` : `${map}[${key}] := ${this.value(value)}`);
	}

	ifStatement({ arms, otherwise }) {
		arms.forEach(({ test, body }, i) => {
			this.line(`${i ? '} else ' : ''}if ${this.value(test)} {`);
			this.depth++;
			this.block(body);
			this.depth--;
		});
		if (otherwise) this.braces('} else', () => this.block(otherwise));
		else this.line('}');
	}

	whileStatement({ test, body }) {
		this.braces(`while ${this.value(test)}`, () => this.block(body));
	}

	countStatement({ name, from, to, body }) {
		const at = pascal(name);
		this.line(`${at} := ${this.value(from)} - 1`);
		this.braces(`loop ${this.value(to)} - ${at}`, () => {
			this.line(`${at} += 1`);
			this.block(body);
		});
	}

	eachStatement({ name, list, body }) {
		this.braces(`for ${pascal(name)} in ${this.value(list)}`, () => this.block(body));
	}

	returnStatement({ value }) {
		this.line(value ? `return ${this.value(value)}` : 'return');
	}

	breakStatement() {
		this.line('break');
	}

	callStatement({ call }) {
		this.line(this.value(call));
	}

	// ======= Module =======

	function(fn) {
		this.line('');
		this.line('/**');
		for (const line of fn.text) this.line(` * ${line}`);
		for (const { name, type, text } of fn.params)
			this.line(` * @param {${typeName(type)}} ${pascal(name)}${text && ` ${text}`}`);
		if (fn.returns.kind !== 'void')
			this.line(` * @returns {${typeName(fn.returns)}}${fn.returnsText && ` ${fn.returnsText}`}`);
		this.line(' */');
		const params = fn.params.map(({ name }) => pascal(name)).join(', ');
		const prefix = fn.isPrivate ? `_${this.prefix}` : this.prefix;
		this.braces(`${prefix}_${pascal(fn.name)}(${params})`, () => this.block(fn.body));
	}

	write() {
		for (const { name, value } of this.module.constants)
			this.line(`global ${this.constant(name)} := ${this.value(value)}`);
		for (const fn of this.module.functions) this.function(fn);
		return `${this.lines.join('\n')}\n`;
	}
}

/**
 * @param {object} module A checked module.
 * @param {{prefix: string, host: string, uses?: Record<string, string>}} names The prefix of its functions, of what
 *   the language provides, and of the modules it uses.
 * @returns {string} The functions, without the header of the file.
 */
const writeAutoHotkey = (module, names) => new AutoHotkeyWriter(module, names).write();

module.exports = { writeAutoHotkey };
