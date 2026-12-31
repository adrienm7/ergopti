// tools/lib/path-literals/loader.cjs

/**
 * ==============================================================================
 * MODULE: Path Reader Loaders
 * DESCRIPTION:
 * Adds the line that loads the generated paths to a shell or PowerShell tool, or
 * to a Lua test or tool, that spells a path before it loads them. Only those
 * get it: they always run from a checkout, whereas a driver script may be
 * installed or piped alone.
 *
 * FEATURES & RATIONALE:
 * 1. The line finds the reader from the script's own folder, so it needs no
 *    variable of the script and can stand above every use.
 * 2. A shell needs BASH_SOURCE for that, so a script for another shell is left.
 * 3. A Lua script cannot require the shared paths before it has them, so it
 *    loads the table beside the manifest, from the variable that holds its root.
 * 4. A later load of the same file at the top level goes: the new one covers it.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');

/** A line of a script, as a pattern of the start of the script's own work. */
const LOADERS = Object.freeze({
	shell: {
		applies: (text) =>
			/^#!.*\bbash\b/.test(text) || /BASH_SOURCE|^# shellcheck shell=bash$/m.test(text),
		start: /^set [-+][a-z].*\n/m,
		// A file others source sets no option: its work starts below its comments.
		sourced: /^(?:(?:#.*\n)+\n+)+/,
		later: /^(?:# shellcheck source=.*\n)?\. "[^"\n]*\/_generated\/paths\.env"\n/m,
		line: (folder) =>
			`# shellcheck source=/dev/null\n. "$(dirname "\${BASH_SOURCE[0]}")/${folder}/_generated/paths.env"\n`
	},
	powershell: {
		applies: () => true,
		start: /^\$ErrorActionPreference = .*\n/m,
		later: /^Import-Module .*RepoPaths\.psm1.*\n/m,
		line: (folder) => `Import-Module (Join-Path $PSScriptRoot '${folder}/RepoPaths.psm1')\n`
	}
});

/**
 * Loads the paths at the start of a tool's work.
 * @param {{rel: string, text: string, language: string}} file The script.
 * @param {Record<string, string>} ids Each path id and its folder.
 * @returns {string} The same text when it cannot or need not be done.
 */
function withLoader({ rel, text, language }, ids) {
	const loader = LOADERS[language];
	if (!loader || !rel.startsWith(`${ids.tools}/`) || !loader.applies(text)) return text;
	const folder = path.posix.relative(path.posix.dirname(rel), ids['tools.lib']);
	const line = loader.line(folder);
	const start = loader.start.exec(text) ?? loader.sourced?.exec(text);
	if (!start || text.includes(line)) return text;
	const at = start.index + start[0].length;
	const after = text.slice(at);
	const later = loader.later.exec(after);
	return text.slice(0, at) + line + (later ? after.replace(later[0], () => '') : after);
}

/** The table a Lua script loads from the root of its checkout. */
const LUA_TABLE = '/manifest/_generated/paths.lua';
/** The name the loaded ids take. */
const LUA_IDS = 'path_ids';

/** What a Lua string is joined to, which holds the root: `root .. "/kit/x"`. */
function rootBefore(text, start) {
	const before = text.slice(Math.max(0, start - 80), start);
	return /([A-Za-z_][\w.]*|assert\(arg\[\d+\]\))\s*\.\.\s*$/.exec(before)?.[1];
}

/** The indentation of a line; a blank one belongs to whatever holds it. */
const indentOf = (line) => (/\S/.test(line) ? /^\s*/.exec(line)[0].length : Infinity);
/** The index of the line that holds a place. */
const lineOf = (text, index) => text.slice(0, index).split('\n').length - 1;

/** Whether a line of Lua is a whole statement: its brackets close and no operator follows. */
function isWhole(line, next) {
	const code = line.replace(/"[^"]*"|'[^']*'/g, '""');
	const opened = (code.match(/[([{]/g) ?? []).length;
	const closed = (code.match(/[)\]}]/g) ?? []).length;
	return (
		opened === closed &&
		!/(?:\.\.|[=,+]|\b(?:and|or|not|do|function.*))\s*$/.test(code) &&
		!/^\s*(?:\.\.|and\b|or\b|[)\]}])/.test(next ?? '')
	);
}

/**
 * The line after which the ids can be loaded for a string, or -1: below the one that defines the
 * variable of the root, else above the statement that reads a field or an argument.
 */
function placeOf(text, lines, start) {
	const root = rootBefore(text, start);
	const here = lineOf(text, start);
	if (!root) return -1;
	if (/\W/.test(root))
		return /^\s*(?:local|package\.path|return)\b/.test(lines[here]) ? here - 1 : -1;
	const defines = new RegExp(`^\\s*local (?:[\\w, ]*\\b)?${root}\\b[\\w, ]*=`);
	let at = here - 1;
	while (at >= 0 && !defines.test(lines[at])) at--;
	if (at < 0) return -1;
	const isOpen = lines
		.slice(at + 1, here + 1)
		.every((line) => indentOf(line) >= indentOf(lines[at]));
	return isOpen && isWhole(lines[at], lines[at + 1]) ? at : -1;
}

/** Whether a stretch of Lua ends a block it did not open. */
function closesBlock(source) {
	const code = source
		.replace(/--\[(=*)\[[\s\S]*?\]\1\]|\[(=*)\[[\s\S]*?\]\2\]/g, '""')
		.replace(/"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|--.*$/gm, '""');
	let depth = 0;
	for (const [word] of code.matchAll(/(?<![\w.])(?:function|do|if|repeat|end|until)\b/g)) {
		depth += word === 'end' || word === 'until' ? -1 : 1;
		if (depth < 0) return true;
	}
	return false;
}

/** Whether the ids are loaded above a string, in a block that is still open there. */
function hasLuaTable(text, start) {
	if (!text.includes(LUA_TABLE)) return false;
	const lines = text.split('\n');
	let open = Infinity;
	for (let at = lineOf(text, start) - 1; at >= 0; at--) {
		const indent = indentOf(lines[at]);
		if (indent <= open && lines[at].includes(LUA_TABLE)) {
			const below = lines.slice(0, at + 1).join('\n').length;
			return !closesBlock(text.slice(below, start));
		}
		open = Math.min(open, indent);
	}
	return false;
}

/**
 * Loads the ids where a Lua test or tool first knows the root of its checkout.
 * @param {string} text The text of the script.
 * @param {number[]} starts Where the strings that spell a path start.
 * @returns {string} The same text when no such line is found.
 */
function withLuaTable(text, starts) {
	let out = text;
	// In the order of the text: every line added so far stands above the next string.
	for (const start of [...starts].sort((a, b) => a - b)) {
		const moved = start + out.length - text.length;
		if (hasLuaTable(out, moved)) continue;
		const lines = out.split('\n');
		const at = placeOf(out, lines, moved);
		const root = rootBefore(out, moved);
		if (at < 0) continue;
		const indent = /^\s*/.exec(lines[/\W/.test(root) ? at + 1 : at])[0];
		lines.splice(at + 1, 0, `${indent}local ${LUA_IDS} = dofile(${root} .. "${LUA_TABLE}").ids`);
		out = lines.join('\n');
	}
	return out;
}

module.exports = { LUA_IDS, hasLuaTable, withLoader, withLuaTable };
