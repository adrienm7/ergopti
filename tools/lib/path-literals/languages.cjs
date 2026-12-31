// tools/lib/path-literals/languages.cjs

/**
 * ==============================================================================
 * MODULE: Path Readers By Language
 * DESCRIPTION:
 * For each language whose strings the codemod rewrites from their regions: when
 * a file can read the generated paths, and how a string gives its literal part
 * up to the reader.
 *
 * FEATURES & RATIONALE:
 * 1. A file must load its reader before the literal. loader.cjs adds the load
 *    where a file surely runs from a checkout; how any other script finds its repository is a
 *    decision of that script, so it is left with that reason, never a guess.
 * 2. Java, Go, C and the style sheets have no string to rewrite today: their
 *    comments are rewritten and a string would be reported.
 * ==============================================================================
 */

'use strict';

const { LUA_IDS, hasLuaTable } = require('./loader.cjs');
const { camelName, upperName } = require('./names.cjs');

/** The language of each file extension. */
const BY_EXTENSION = Object.freeze({
	'.cjs': 'javascript',
	'.mjs': 'javascript',
	'.js': 'javascript',
	'.py': 'python',
	'.lua': 'lua',
	'.luacheckrc': 'lua',
	'.ahk': 'autohotkey',
	'.sh': 'shell',
	'.ps1': 'powershell',
	'.psm1': 'powershell',
	'.swift': 'swift',
	'.java': 'java',
	'.go': 'go',
	'.c': 'c',
	'.h': 'c',
	'.cpp': 'c',
	'.hpp': 'c',
	'.cs': 'csharp',
	'.css': 'css',
	'.sql': 'sql',
	'.toml': 'toml',
	'.yml': 'yaml',
	'.yaml': 'yaml',
	'.plist': 'xml',
	'.xml': 'xml'
});

/** Whether a line stands above the one that holds a place: a line cannot read what it loads. */
const above = (pattern) => (text, index) => {
	const at = text.search(pattern);
	return at >= 0 && at < text.lastIndexOf('\n', index - 1);
};

/**
 * One language's way to read a path inside a string.
 * @typedef {object} StringReader
 * @property {(text: string, index: number, rel: string, region: object) => boolean} ready
 *   Whether the reader is loaded there.
 * @property {(hit: object, region: object, text: string) => {start: number, end: number,
 *   text: string}|null} edit The edit of one hit, or null when the string cannot give it up.
 */

/** Closes the string, joins the reader, opens it again; an empty half disappears. */
const joined = (operator, read) => (hit, region, text) => {
	if (region.open.length > 1) return null;
	const end = hit.index + hit.match.length;
	const first = hit.index === region.start + 1;
	const last = end === region.end - 1;
	return {
		start: first ? region.start : hit.index,
		end: last ? region.end : end,
		text:
			(first ? '' : `${region.open}${operator}`) +
			read(hit.id) +
			(last ? '' : `${operator}${text[region.start]}`)
	};
};

/**
 * The same for a Lua text in long brackets, which often holds a program of another language. Only
 * where the text is a plain operand, and never before a line break: a bracket that opens on one
 * drops it.
 */
function joinedLong(hit, region, text, read) {
	const end = hit.index + hit.match.length;
	const before = text.slice(0, region.start);
	const isOperand =
		/(?:[=(,{]|\.\.|\breturn)\s*$/.test(before) && !/^\s*[:[({]/.test(text.slice(region.end));
	if (!isOperand || /[\r\n]/.test(text[end])) return null;
	return {
		start: hit.index,
		end,
		text: `${region.open.replaceAll('[', ']')} .. ${read(hit.id)} .. ${region.open}`
	};
}

/** Writes the reader inside a string that takes expressions. */
const inside = (read) => (hit, region) =>
	region.type === 'code' || region.text === 'interpolated'
		? { start: hit.index, end: hit.index + hit.match.length, text: read(hit.id) }
		: null;

/**
 * Whether a Lua file still builds package.path at a place: no module can be required yet. The
 * assignment may hold the place itself, over several lines joined by an operator.
 */
function buildsModulePath(text, index) {
	const assignment = /package\.path\s*=/g;
	if (assignment.test(text.slice(index))) return true;
	const start = [...text.slice(0, index).matchAll(assignment)].at(-1)?.index;
	if (start === undefined) return false;
	return !/(?<!\.\.|[=(,])[ \t]*\n(?!\s*\.\.)/.test(text.slice(start, index));
}

/** A test: it runs from a checkout, with the modules of its driver. */
const IS_TEST = /(?:^|\/)tests\//;

/** @type {Record<string, StringReader>} */
const STRING_READERS = Object.freeze({
	lua: {
		ready: (text, index, rel, region) =>
			hasLuaTable(text, region.start) || (IS_TEST.test(rel) && !buildsModulePath(text, index)),
		edit: (hit, region, text) => {
			const table = hasLuaTable(text, region.start)
				? LUA_IDS
				: 'require("core.text._generated.repo_paths").ids';
			const read = (id) => `${table}["${id}"]`;
			if (region.open.length > 1) return joinedLong(hit, region, text, read);
			return joined(' .. ', read)(hit, region, text);
		}
	},
	autohotkey: {
		// A fixture is a script of its own, or a part of one: it holds only what that includes.
		ready: (text, index, rel) =>
			IS_TEST.test(rel) && (!/\/fixtures\//.test(rel) || /[\\/]repo_paths\.ahk/.test(text)),
		edit: joined(' . ', (id) => `RepoPaths.Ids["${id}"]`)
	},
	shell: {
		ready: above(/^\s*\. .*_generated\/paths\.env/m),
		edit: inside((id) => `\${P_${upperName(id)}}`)
	},
	powershell: {
		ready: above(/^\s*Import-Module .*RepoPaths\.psm1/m),
		edit: (hit, region, text) => {
			const rest = text.slice(hit.index + hit.match.length, region.end - 1);
			if (hit.index !== region.start + 1 || !/^(?:[/\\][^$`]*)?$/.test(rest)) return null;
			const below = rest.slice(1).replace(/\\/g, '/');
			const child = below ? ` -Child '${below}'` : '';
			return {
				start: region.start,
				end: region.end,
				text: `(Get-RepoRel -Id '${hit.id}'${child})`
			};
		}
	},
	swift: {
		ready: (text, index, rel) => /(?:^|\/)launcher\/(?:Sources|Tests)\//.test(rel),
		edit: inside((id) => `\\(RepoPaths.${camelName(id)})`)
	}
});

module.exports = { BY_EXTENSION, STRING_READERS };
