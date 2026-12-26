// tools/lib/shared-lua/java.cjs

/**
 * ==============================================================================
 * MODULE: Shared Lua, In Java
 * DESCRIPTION:
 * Writes a checked module as one Java 8 class of static functions, without a
 * lambda (the Android build has no desugaring). A record is a nested class; what
 * the language provides is a class of its own, written by hand.
 * ==============================================================================
 */

'use strict';

const RESERVED = new Set(['class', 'default', 'double', 'final', 'int', 'long', 'new', 'package']);
const SIGNS = { and: '&&', or: '||', '..': '+', '~=': '!=' };
const BOXES = { int: 'Integer', boolean: 'Boolean' };

/** A Lua name in Java. */
function camel(name) {
	const out = name.replace(/_(\w)/g, (_, letter) => letter.toUpperCase());
	if (RESERVED.has(out)) throw new TypeError(`« ${name} » is a word of Java`);
	return out;
}

/** A type in Java, boxed inside a list or a map. */
function typeName(type, boxed = false) {
	const names = { integer: 'int', string: 'String', boolean: 'boolean', void: 'void' };
	const name =
		type.kind === 'record'
			? type.name
			: type.kind === 'list'
				? `List<${typeName(type.of, true)}>`
				: type.kind === 'map'
					? `Map<String, ${typeName(type.of, true)}>`
					: names[type.kind];
	return boxed ? (BOXES[name] ?? name) : name;
}

/** Writes one module. */
class JavaWriter {
	constructor(module, { name, host }) {
		this.module = module;
		this.name = name;
		this.host = host;
		this.lines = [];
		this.depth = 0;
	}

	line(text) {
		this.lines.push(text && '\t'.repeat(this.depth) + text);
	}

	/** A line that opens a block, what is in it, and its end. */
	braces(opening, inside, closing = '}') {
		this.line(`${opening} {`);
		this.depth++;
		inside();
		this.depth--;
		this.line(closing);
	}

	// ======= Values =======

	value(node) {
		const write = {
			number: () => node.value,
			boolean: () => node.value,
			nil: () => 'null',
			text: () => JSON.stringify(node.value),
			name: () => (/^[A-Z]/.test(node.name) ? node.name : camel(node.name)),
			group: () => `(${this.value(node.of)})`,
			field: () => `${this.value(node.of)}.${camel(node.name)}`,
			entry: () => `${this.value(node.of)}.get(${this.value(node.key)})`,
			unary: () =>
				node.sign === '#' ? `${this.value(node.of)}.size()` : `!${this.value(node.of)}`,
			table: () => this.table(node),
			binary: () => this.binary(node),
			call: () => this.call(node)
		};
		return write[node.is]();
	}

	table({ type, fields }) {
		if (type.kind === 'list') return `new ArrayList<${typeName(type.of, true)}>()`;
		if (type.kind === 'map') return `new HashMap<String, ${typeName(type.of, true)}>()`;
		const values = this.module.records[type.name].map(({ name }) =>
			this.value(fields.find((field) => field.name === name).value)
		);
		return `new ${type.name}(${values.join(', ')})`;
	}

	binary({ sign, left, right }) {
		const [a, b] = [this.value(left), this.value(right)];
		if (left.type?.kind === 'string' && ['==', '~='].includes(sign))
			return `${sign === '==' ? '' : '!'}${a}.equals(${b})`;
		return `${a} ${SIGNS[sign] ?? sign} ${b}`;
	}

	call({ of, values }) {
		const owner = of.of?.name === 'Host' ? `${this.host}.` : '';
		return `${owner}${camel(of.name)}(${values.map((value) => this.value(value)).join(', ')})`;
	}

	// ======= Statements =======

	block(statements) {
		for (const statement of statements) this[`${statement.is}Statement`](statement);
	}

	localStatement({ name, value, type }) {
		this.line(`${typeName(type)} ${camel(name)} = ${this.value(value)};`);
	}

	setStatement({ to, value, removes }) {
		if (to.is !== 'entry') return this.line(`${this.value(to)} = ${this.value(value)};`);
		const [map, key] = [this.value(to.of), this.value(to.key)];
		return this.line(
			removes ? `${map}.remove(${key});` : `${map}.put(${key}, ${this.value(value)});`
		);
	}

	ifStatement({ arms, otherwise }) {
		arms.forEach(({ test, body }, i) => {
			this.line(`${i ? '} else ' : ''}if (${this.value(test)}) {`);
			this.depth++;
			this.block(body);
			this.depth--;
		});
		if (otherwise) this.braces('} else', () => this.block(otherwise));
		else this.line('}');
	}

	whileStatement({ test, body }) {
		this.braces(`while (${this.value(test)})`, () => this.block(body));
	}

	countStatement({ name, from, to, body }) {
		const at = camel(name);
		// Lua reads the last number once, before the first turn.
		this.line(`int ${at}Last = ${this.value(to)};`);
		this.braces(`for (int ${at} = ${this.value(from)}; ${at} <= ${at}Last; ${at}++)`, () =>
			this.block(body)
		);
	}

	eachStatement({ name, list, type, body }) {
		this.braces(`for (${typeName(type)} ${camel(name)} : ${this.value(list)})`, () =>
			this.block(body)
		);
	}

	returnStatement({ value }) {
		this.line(value ? `return ${this.value(value)};` : 'return;');
	}

	breakStatement() {
		this.line('break;');
	}

	callStatement({ call }) {
		this.line(`${this.value(call)};`);
	}

	// ======= Module =======

	/** A documentation comment. */
	notes({ text, params = [], returnsText }) {
		const tags = [
			...params
				.filter((param) => param.text)
				.map((param) => `@param ${camel(param.name)} ${param.text}`),
			...(returnsText ? [`@return ${returnsText}`] : [])
		];
		const lines = [...text, ...tags];
		if (!lines.length) return;
		this.line('/**');
		for (const line of lines) this.line(` * ${line}`);
		this.line(' */');
	}

	record(name, fields) {
		this.line('');
		this.braces(`public static final class ${name}`, () => {
			for (const field of fields) this.line(`public ${typeName(field.type)} ${camel(field.name)};`);
			const params = fields.map((field) => `${typeName(field.type)} ${camel(field.name)}`);
			this.line('');
			this.braces(`public ${name}(${params.join(', ')})`, () => {
				for (const field of fields) this.line(`this.${camel(field.name)} = ${camel(field.name)};`);
			});
		});
	}

	function(fn) {
		this.line('');
		this.notes(fn);
		const params = fn.params.map(({ name, type }) => `${typeName(type)} ${camel(name)}`);
		this.braces(
			`${fn.isPrivate ? 'private' : 'public'} static ${typeName(fn.returns)} ${camel(fn.name)}(${params.join(', ')})`,
			() => this.block(fn.body)
		);
	}

	write() {
		this.braces(`public final class ${this.name}`, () => {
			for (const { name, value } of this.module.constants)
				this.line(
					`private static final ${value.is === 'number' ? 'int' : 'String'} ${name} = ${this.value(value)};`
				);
			this.line('');
			this.line(`private ${this.name}() {}`);
			for (const [name, fields] of Object.entries(this.module.records))
				if (fields.length) this.record(name, fields);
			for (const fn of this.module.functions) this.function(fn);
		});
		return `${this.lines.join('\n')}\n`;
	}
}

/**
 * @param {object} module A checked module.
 * @param {{name: string, host: string}} names The class, and the one of what the language provides.
 * @returns {string} The class, without its package and imports.
 */
const writeJava = (module, names) => new JavaWriter(module, names).write();

module.exports = { writeJava };
