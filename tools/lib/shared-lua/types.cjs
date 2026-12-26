// tools/lib/shared-lua/types.cjs

/**
 * ==============================================================================
 * MODULE: Shared Lua, Types
 * DESCRIPTION:
 * The types of the annotations: integer, string, boolean, void, a record by its
 * name, list<…>, map<string, …>, and T for what a list function works on. « ? »
 * after a record, a list or a map says that it may be nil.
 * ==============================================================================
 */

'use strict';

const SCALARS = new Set(['integer', 'string', 'boolean', 'void']);

const INTEGER = { kind: 'integer' };
const STRING = { kind: 'string' };
const BOOLEAN = { kind: 'boolean' };
const VOID = { kind: 'void' };

/**
 * @param {string} text A type as an annotation writes it.
 * @returns {{kind: string, name?: string, of?: object, optional?: boolean}} The type.
 */
function parseType(text) {
	const optional = text.endsWith('?');
	const bare = optional ? text.slice(0, -1) : text;
	if (SCALARS.has(bare) && !optional) return { kind: bare };
	const holder = /^(?:(list)<|(map)<string, )(.+)>$/.exec(bare);
	if (holder) return { kind: holder[1] ?? holder[2], of: parseType(holder[3]), optional };
	if (bare === 'T') return { kind: 'any' };
	if (/^[A-Z]\w*$/.test(bare)) return { kind: 'record', name: bare, optional };
	throw new TypeError(`« ${text} » is no type of the subset`);
}

/**
 * @param {object} type A type.
 * @returns {string} It as an annotation writes it.
 */
function showType(type) {
	const end = type.optional ? '?' : '';
	if (type.kind === 'record') return type.name + end;
	if (type.kind === 'list') return `list<${showType(type.of)}>${end}`;
	if (type.kind === 'map') return `map<string, ${showType(type.of)}>${end}`;
	return type.kind;
}

/**
 * Whether a value of one type can be given where another is asked. T takes the
 * first type it meets and keeps it for the rest of the call.
 * @param {object} asked The type asked.
 * @param {object} given The type given.
 * @param {{of?: object}} any What T stands for in this call.
 * @returns {boolean} Whether they agree.
 */
function agrees(asked, given, any = {}) {
	if (asked.kind === 'any') {
		any.of ??= given;
		return agrees(any.of, given);
	}
	if (asked.kind !== given.kind || asked.name !== given.name) return false;
	return !asked.of || agrees(asked.of, given.of, any);
}

/** A type without its « ? ». */
const present = (type) => ({ ...type, optional: false });

/** Whether a value of this type can be nil. */
const canBeNil = (type) => ['record', 'list', 'map'].includes(type.kind);

module.exports = {
	BOOLEAN,
	INTEGER,
	STRING,
	VOID,
	agrees,
	canBeNil,
	parseType,
	present,
	showType
};
