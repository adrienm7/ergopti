// tools/lib/lua-literal.cjs

/**
 * ==============================================================================
 * MODULE: Lua Literals
 * DESCRIPTION:
 * Writes a JSON value as the Lua expression that builds it, for the generators
 * that hand a table to the macOS and Linux drivers.
 * ==============================================================================
 */

'use strict';

/**
 * Escapes a text for a double-quoted Lua string.
 * @param {string} s The text.
 * @returns {string} The escaped text, without its quotes.
 */
function luaEscapeString(s) {
	return String(s)
		.replace(/\\/g, '\\\\')
		.replace(/"/g, '\\"')
		.replace(/\r/g, '\\r')
		.replace(/\n/g, '\\n')
		.replace(/\t/g, '\\t');
}

/**
 * One JSON value as a Lua expression, on one line. Lua has no null: such a member
 * is absent, as the drivers' JSON reader leaves it.
 * @param {*} value The value.
 * @returns {string} The expression.
 * @throws {Error} On a value JSON cannot hold.
 */
function luaLiteral(value) {
	if (value === null || value === undefined) return 'nil';
	if (typeof value === 'boolean') return value ? 'true' : 'false';
	if (typeof value === 'number') return String(value);
	if (typeof value === 'string') return `"${luaEscapeString(value)}"`;
	if (Array.isArray(value)) {
		return `{ ${value.map((v) => luaLiteral(v)).join(', ')} }`;
	}
	if (typeof value === 'object') {
		const entries = Object.entries(value).map(([k, v]) => {
			const keyLit = /^[a-zA-Z_][a-zA-Z0-9_]*$/.test(k) ? k : `["${luaEscapeString(k)}"]`;
			return `${keyLit} = ${luaLiteral(v)}`;
		});
		return `{ ${entries.join(', ')} }`;
	}
	throw new Error(`cannot represent ${typeof value} in Lua literal`);
}

module.exports = Object.freeze({ luaEscapeString, luaLiteral });
