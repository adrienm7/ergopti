// tools/lib/shared-lua/checker.cjs

/**
 * ==============================================================================
 * MODULE: Shared Lua, Types Of A Module
 * DESCRIPTION:
 * Gives every value of a parsed module its type and refuses what the targets
 * would do differently: a number used as a condition, a comparison of records, a
 * record with a missing field, a name no scope has.
 * ==============================================================================
 */

'use strict';

const { Refused } = require('./lexer.cjs');
const {
	BOOLEAN,
	INTEGER,
	STRING,
	VOID,
	agrees,
	canBeNil,
	present,
	showType
} = require('./types.cjs');

/** Checks one function. */
class Checker {
	/**
	 * @param {object} module A parsed module.
	 * @param {Map<string, object>} host What the languages provide.
	 * @param {object} fn The function.
	 * @param {Record<string, object>} uses The checked modules it calls, by the name it gives them.
	 */
	constructor(module, host, fn, uses) {
		this.module = module;
		this.uses = uses;
		this.host = host;
		this.fn = fn;
		const constants = module.constants.map(({ name, value }) => [
			name,
			value.is === 'number' ? INTEGER : STRING
		]);
		this.scopes = [new Map(constants), new Map(fn.params.map(({ name, type }) => [name, type]))];
	}

	refuse(message, node) {
		throw new Refused(`${this.fn.name}: ${message}`, node.line);
	}

	/** The type of a value, noted on it. */
	type(node, wanted) {
		node.type = this[`${node.is}Type`](node, wanted);
		return node.type;
	}

	/** Checks that a value has a type. */
	need(node, wanted, any) {
		const given = this.type(node, wanted);
		if (!agrees(wanted, given, any))
			this.refuse(
				`${showType((wanted.kind === 'any' && any?.of) || wanted)} is expected, not ${showType(given)}`,
				node
			);
		if (given.optional && node.is === 'entry')
			this.refuse('what a map answers may be nil: put it in a local and test it', node);
		return given;
	}

	// ======= Values =======

	numberType() {
		return INTEGER;
	}

	textType() {
		return STRING;
	}

	booleanType() {
		return BOOLEAN;
	}

	nilType(node, wanted) {
		if (!wanted?.optional)
			this.refuse('nil is only compared, returned as a « ? », or put in a map', node);
		return wanted;
	}

	groupType(node, wanted) {
		return this.type(node.of, wanted);
	}

	nameType(node) {
		const scope = this.scopes.findLast((names) => names.has(node.name));
		if (!scope) this.refuse(`« ${node.name} » is unknown`, node);
		return scope.get(node.name);
	}

	tableType(node, wanted) {
		if (!wanted) this.refuse('a table names its type with --- @type', node);
		if (wanted.kind !== 'record') {
			if (node.fields.length) this.refuse('a list or a map begins empty', node);
			return present(wanted);
		}
		const fields = this.fields(wanted, node);
		const names = (list) =>
			list
				.map(({ name }) => name)
				.sort()
				.join(', ');
		if (names(fields) !== names(node.fields))
			this.refuse(`${wanted.name} has exactly the fields ${names(fields)}`, node);
		for (const { name, value } of node.fields)
			this.need(value, fields.find((field) => field.name === name).type);
		return present(wanted);
	}

	fields(type, node) {
		const fields =
			type.kind === 'record' && (this.module.records[type.name] ?? this.borrowed(type));
		if (!fields?.length) this.refuse(`${showType(type)} has no field`, node);
		return fields;
	}

	/** The fields of a record that belongs to a module this one uses. */
	borrowed({ name }) {
		const owner = this.module.borrowed[name];
		return owner && this.uses[owner].records[name];
	}

	fieldType(node) {
		const of = this.need(node.of, this.type(node.of));
		const field = this.fields(of, node).find(({ name }) => name === node.name);
		if (!field) this.refuse(`${showType(of)} has no field ${node.name}`, node);
		return field.type;
	}

	entryType(node) {
		const of = this.type(node.of);
		if (of.kind !== 'map') this.refuse('only a map is read with [ ]', node);
		if (!canBeNil(of.of)) this.refuse('a map holds records, lists or maps', node);
		this.need(node.key, STRING);
		return { ...of.of, optional: true };
	}

	unaryType(node) {
		if (node.sign === 'not') return this.need(node.of, BOOLEAN);
		if (this.type(node.of).kind !== 'list') this.refuse('# counts the items of a list', node);
		return INTEGER;
	}

	binaryType({ sign, left, right, ...node }) {
		if (sign === '==' || sign === '~=') return this.compared(left, right, node);
		const both = sign === '..' ? STRING : ['and', 'or'].includes(sign) ? BOOLEAN : INTEGER;
		this.need(left, both);
		this.need(right, both);
		return ['+', '-', '*'].includes(sign) ? INTEGER : sign === '..' ? STRING : BOOLEAN;
	}

	compared(left, right, node) {
		const type = this.type(left);
		if (canBeNil(type) !== (right.is === 'nil'))
			this.refuse('a record, a list or a map is compared with nil, and nothing else is', node);
		if (right.is !== 'nil') this.need(right, type);
		return BOOLEAN;
	}

	callType(node) {
		const { of, values } = node;
		const owner = of.is === 'field' ? `${of.of.name}.` : '';
		const own = this.module.functions.find(
			({ name, isPrivate }) => name === of.name && owner === (isPrivate ? '' : 'M.')
		);
		const theirs = this.uses[owner.slice(0, -1)]?.functions.find(
			({ name, isPrivate }) => name === of.name && !isPrivate
		);
		const called = owner === 'Host.' ? this.host.get(of.name) : (own ?? theirs);
		if (!called) this.refuse(`${owner}${of.name}() is unknown`, node);
		if (called.params.length !== values.length)
			this.refuse(`${owner}${of.name}() takes ${called.params.length} values`, node);
		const any = {};
		called.params.forEach(({ type }, i) => this.need(values[i], type, any));
		const { returns } = called;
		if (returns.kind === 'any') return any.of;
		return returns.of?.kind === 'any' ? { ...returns, of: any.of } : returns;
	}

	// ======= Statements =======

	/** Checks statements in a scope of their own, with the names a loop gives. */
	block(statements, names = []) {
		this.scopes.push(new Map(names));
		for (const statement of statements) this[`${statement.is}Statement`](statement);
		this.scopes.pop();
	}

	localStatement(node) {
		const type = this.type(node.value, node.type);
		if (node.type && !agrees(node.type, type))
			this.refuse('its @type differs from its value', node);
		if (this.scopes.some((names) => names.has(node.name)))
			this.refuse(`« ${node.name} » is already a name here`, node);
		node.type = type;
		this.scopes.at(-1).set(node.name, type);
	}

	setStatement(node) {
		const type = this.type(node.to);
		if (node.to.is === 'entry' && node.value.is === 'nil') node.removes = true;
		else if (type.optional && node.to.is === 'name') {
			if (!agrees(type, this.type(node.value, type))) this.refuse('its type changes', node);
		} else this.need(node.value, present(type));
	}

	ifStatement({ arms, otherwise }) {
		for (const { test, body } of arms) {
			this.need(test, BOOLEAN);
			this.block(body);
		}
		if (otherwise) this.block(otherwise);
	}

	whileStatement({ test, body }) {
		this.need(test, BOOLEAN);
		this.block(body);
	}

	countStatement({ name, from, to, body }) {
		this.need(from, INTEGER);
		this.need(to, INTEGER);
		this.block(body, [[name, INTEGER]]);
	}

	eachStatement(node) {
		const list = this.type(node.list);
		if (list.kind !== 'list') this.refuse('ipairs() walks a list', node);
		node.type = list.of;
		this.block(node.body, [[node.name, list.of]]);
	}

	returnStatement(node) {
		const { returns } = this.fn;
		if ((returns === VOID) !== (node.value === null))
			this.refuse('what it returns is not its @return', node);
		if (node.value) this.need(node.value, returns);
	}

	breakStatement() {}

	callStatement({ call }) {
		this.type(call);
	}
}

/**
 * Checks a module and notes the type of each value on it.
 * @param {object} module What parse() read.
 * @param {Map<string, object>} host What signatures() read.
 * @param {Record<string, object>} [uses] The checked modules it calls, by the name it gives them.
 * @returns {object} The same module, with the owner of each record it borrows.
 */
function check(module, host, uses = {}) {
	module.borrowed = {};
	for (const [owner, { records }] of Object.entries(uses))
		for (const [name, fields] of Object.entries(records))
			if (fields.length && !module.records[name]) module.borrowed[name] = owner;
	for (const fn of module.functions) new Checker(module, host, fn, uses).block(fn.body);
	return module;
}

module.exports = { check };
