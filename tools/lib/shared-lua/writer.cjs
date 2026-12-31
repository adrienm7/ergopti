// tools/lib/shared-lua/writer.cjs

/**
 * ==============================================================================
 * MODULE: Writing The Small Lua
 * DESCRIPTION:
 * The lines of a generated module of the small shared Lua: its functions with the
 * annotations the checker reads, its lists and its section banners.
 * ==============================================================================
 */

'use strict';

const BANNER_WIDTH = 37;

/**
 * The banner of a section, after the empty lines that part it from the one before.
 * @param {number} number Its place.
 * @param {string} title Its title.
 * @returns {string[]} The lines.
 */
function banner(number, title) {
	const line = `-- ${'='.repeat(BANNER_WIDTH)}`;
	const text = `-- ======= ${number}/ ${title} `;
	return ['', '', '', '', '', line, line, text.padEnd(line.length, '='), line, line, ''];
}

/**
 * A function with its annotations.
 * @param {string} text What it is for.
 * @param {[string, string][]} params Each name and its type.
 * @param {string} returns The type it answers.
 * @param {string} name « function M.x » or « local function x ».
 * @param {string[]} body Its lines.
 * @returns {string[]} The lines.
 */
const luaFunction = (text, params, returns, name, body) => [
	`--- ${text}`,
	...params.map(([param, type]) => `--- @param ${param} ${type}`),
	`--- @return ${returns}`,
	`${name}(${params.map(([param]) => param).join(', ')})`,
	...body,
	'end',
	''
];

/** The lines that add values to the list « out ». */
const adds = (values, indent = '\t') => values.map((value) => `${indent}Host.add(out, ${value})`);

/** The body that answers a list of a type, filled by lines. */
const listBody = (type, lines) => [
	`\tlocal out = {} --- @type list<${type}>`,
	...lines,
	'\treturn out'
];

/** The texts as Lua writes them. */
const quoted = (texts) => texts.map((text) => `"${text}"`);

module.exports = { adds, banner, listBody, luaFunction, quoted };
