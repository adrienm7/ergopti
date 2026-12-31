// tools/lib/flat-constants.cjs

/**
 * ==============================================================================
 * MODULE: Flat Constants
 * DESCRIPTION:
 * Projects a catalog file of plain constants, grouped one level deep, into the
 * Lua engine macOS and Linux share and into the Windows driver, so a file one of
 * them writes is one the two others read. The metrics vault and the backup file
 * keep their formats this way.
 * ==============================================================================
 */
'use strict';

const fs = require('node:fs');
const path = require('node:path');

const NAME = /^[a-z][a-z0-9_]*$/;

/** A literal Lua and AutoHotkey read the same way. */
const literal = (value) => (typeof value === 'string' ? `"${value}"` : String(value));

/**
 * Reads the constants, and fails fast on a value the drivers could not read the same way.
 * @param {string} source Absolute path of the catalog file.
 * @param {Record<string, string>} ahkNames The Windows constant of each value that driver reads, by dotted key.
 * @returns {{lua: (header: string) => string, ahk: (header: string) => string}} The two files, below their header.
 */
function flatConstants(source, ahkNames) {
	const file = path.basename(source);
	const data = JSON.parse(fs.readFileSync(source, 'utf8'));
	const groups = Object.entries(data).filter(([name]) => name !== '_description');
	const lookup = (key) => {
		const [group, name] = key.split('.');
		return data[group]?.[name];
	};
	for (const [group, values] of groups)
		for (const [name, value] of Object.entries(values)) {
			const where = `${file}: ${group}.${name}`;
			if (!NAME.test(group) || !NAME.test(name)) throw new Error(`${where} is no constant name.`);
			// Printable ASCII without a quote, a backslash or AutoHotkey's escape character
			const text = typeof value === 'string' && /^[ !#-[\]-_a-~]+$/.test(value);
			if (!text && !(Number.isInteger(value) && value > 0))
				throw new Error(`${where} must be a plain text or a positive integer.`);
		}
	for (const [name, key] of Object.entries(ahkNames))
		if (lookup(key) === undefined) throw new Error(`${name} reads the missing ${key}.`);
	return {
		lua(header) {
			const body = groups.map(([group, values]) => {
				const lines = Object.entries(values).map(
					([name, value]) => `\t\t${name} = ${literal(value)},`
				);
				return `\t${group} = {\n${lines.join('\n')}\n\t},`;
			});
			return `${header}return {\n${body.join('\n')}\n}\n`;
		},
		ahk(header) {
			const lines = Object.entries(ahkNames).map(
				([name, key]) => `global ${name} := ${literal(lookup(key))}`
			);
			return `\uFEFF${header}\n${lines.join('\n')}\n`;
		}
	};
}

module.exports = { flatConstants };
