// tools/lib/drivers/ahk-include-merge.cjs

/**
 * ==============================================================================
 * MODULE: AutoHotkey Include Merge
 * DESCRIPTION:
 * Writes an AutoHotkey script and every file it includes as one text, the way
 * the compiler embeds it, so the cost of opening the files can be told from the
 * cost of parsing the code.
 *
 * FEATURES & RATIONALE:
 * 1. AutoHotkey's own rules: a file is included once, a folder named by an
 *    #Include becomes the base of the next relative paths of that file only, and
 *    `*i` skips what is absent. Any other missing file raises.
 * 2. Lines keep their order and text. A stripped merge leaves out the lines that
 *    hold only a comment or nothing, never the end of a line: a semicolon there
 *    may belong to a string or a continuation section.
 * 3. For measurements only: A_LineFile names the merged file.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const INCLUDE = /^#Include\s+(\*i\s+)?(.*?)(?:\s+;.*)?$/i;

/**
 * The path an #Include names.
 * @param {string} target The text after #Include.
 * @param {{scriptDir: string, file: string, base: string}} at Where it is written.
 * @returns {string} An absolute path.
 */
function resolveInclude(target, at) {
	const expanded = target
		.replace(/^["<]|[">]$/g, '')
		.replace(/%A_ScriptDir%/gi, at.scriptDir)
		.replace(/%A_LineFile%/gi, at.file)
		.replace(/%LocalAppData%/gi, process.env.LOCALAPPDATA || at.scriptDir)
		.replace(/\\/g, '/');
	return path.resolve(at.base, expanded);
}

/**
 * The lines of a file that are code, block comments and blank lines left out.
 * @param {string[]} lines
 * @returns {string[]}
 */
function codeLines(lines) {
	let inBlock = false;
	return lines.filter((line) => {
		const text = line.trim();
		if (inBlock) {
			if (/^\*\/|\*\/$/.test(text)) inBlock = false;
			return false;
		}
		if (text.startsWith('/*')) {
			inBlock = !text.endsWith('*/');
			return false;
		}
		return text !== '' && !text.startsWith(';');
	});
}

/**
 * Merges a script with everything it includes.
 * @param {string} entry Absolute path of the script.
 * @param {{strip?: boolean}} [options] strip: leave the comment lines out.
 * @returns {{text: string, files: number}}
 */
function mergeIncludes(entry, { strip = false } = {}) {
	const scriptDir = path.dirname(entry);
	const seen = new Set();
	const merged = [];
	/** Appends one file, its includes in place. */
	function append(file, optional) {
		const key = file.toLowerCase();
		if (seen.has(key)) return;
		if (!fs.existsSync(file)) {
			if (optional) return;
			throw new Error(`Included file missing: ${file}`);
		}
		seen.add(key);
		let base = path.dirname(file);
		const lines = fs
			.readFileSync(file, 'utf8')
			.replace(/^\uFEFF/, '')
			.split(/\r?\n/);
		for (const line of strip ? codeLines(lines) : lines) {
			const include = INCLUDE.exec(line.trim());
			if (!include) {
				merged.push(line);
				continue;
			}
			const target = resolveInclude(include[2], { scriptDir, file, base });
			if (fs.existsSync(target) && fs.statSync(target).isDirectory()) base = target;
			else append(target, Boolean(include[1]));
		}
	}
	append(entry, false);
	return { text: `\uFEFF${merged.join('\n')}`, files: seen.size };
}

module.exports = { mergeIncludes };
