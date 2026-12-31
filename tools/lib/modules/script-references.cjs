// tools/lib/modules/script-references.cjs

/**
 * ==============================================================================
 * MODULE: Paths a Script Takes From Its Own Place
 * DESCRIPTION:
 * What a PowerShell, shell, Python or JavaScript source names by climbing from
 * its own folder, resolved from the text alone. Most of these scripts run on one
 * system only, so a climb left behind by a move is seen by no other machine: on
 * 2026-12-31 the Windows build of the Lua host went up one folder of the two its
 * script had moved down, and only a real Windows runner said so.
 *
 * FEATURES & RATIONALE:
 * 1. A source is reduced, not parsed: the script's own place becomes a known path,
 *    then each call that takes a known path and constant text becomes a known path
 *    in turn, until nothing changes. What a variable part ends stays unknown.
 * 2. A name assigned one known path alone is followed. One assigned twice, or from
 *    anything else, is unknown: a guess would accuse a sound script.
 * 3. Only a path that climbed is reported. A file beside the script moves with it.
 * ==============================================================================
 */

'use strict';

const posix = require('node:path').posix;

/** A known path in the text being reduced: no source holds these characters. */
const OPEN = '\u0001';
const CLOSE = '\u0002';
/** Marks a path reached by going up. */
const CLIMBED = '\u0003';
const KNOWN = `${OPEN}([^${OPEN}${CLOSE}]*)${CLOSE}`;
/** Constant text between quotes: no variable, no interpolation. */
const TEXT = `(?:'([^'$\`{}\\n]*)'|"([^"$\`{}\\n]*)")`;

const known = (value) => `${OPEN}${value}${CLOSE}`;
const isClimb = (value) => value.startsWith(CLIMBED);
const bare = (value) => (isClimb(value) ? value.slice(1) : value);

/**
 * Goes from a known path to another by a relative path.
 * @param {string} value The known path.
 * @param {string} relative What follows it.
 * @returns {string}
 */
function step(value, relative) {
	const parts = relative.replace(/\\/g, '/').split('/').filter(Boolean);
	const climbs = isClimb(value) || parts.includes('..');
	return (climbs ? CLIMBED : '') + posix.normalize(posix.join(bare(value), ...parts, '.'));
}

const up = (value) => step(value, '..');

/** The constant texts of a list of arguments. */
const texts = (list) =>
	[...list.matchAll(new RegExp(TEXT, 'g'))].map(([, single, double]) => single ?? double);

/** Rewrites every match of a pattern, whose first group is a known path. */
const rule = (source, replace) => ({
	re: new RegExp(source, 'g'),
	replace: (_match, value, ...rest) => known(replace(value, ...rest))
});

const same = (value) => value;

/**
 * Each language: the text that is no code of this script (a comment block, a program it
 * writes elsewhere), where a script stands, what reduces, and what assigns a name.
 */
const LANGUAGES = Object.freeze({
	ps1: {
		foreign: /<#[\s\S]*?#>|@(['"])[ \t]*\n[\s\S]*?\n\1@/g,
		comment: /(^|\s)#[^\n]*/g,
		starts: (file) => [[/\$PSScriptRoot\b/g, posix.dirname(file)]],
		rules: [
			rule(
				`Split-Path\\s+(?:-(?:Parent|LiteralPath|Path)\\s+)*${KNOWN}(?:\\s+-Parent)?(?!\\s+-)`,
				up
			),
			rule(
				`Join-Path\\s+(?:-Path\\s+)?${KNOWN}\\s+(?:-ChildPath\\s+)?${TEXT}`,
				(value, single, double) => step(value, single ?? double)
			),
			rule(
				`\\[(?:System\\.)?IO\\.Path\\]::Combine\\(\\s*${KNOWN}((?:\\s*,\\s*${TEXT})+)\\s*\\)`,
				(value, list) => texts(list).reduce(step, value)
			),
			rule(`\\[(?:System\\.)?IO\\.Path\\]::GetFullPath\\(\\s*${KNOWN}\\s*\\)`, same),
			rule(`Resolve-Path\\s+(?:-LiteralPath\\s+)?${KNOWN}`, same),
			rule(
				`\\(\\s*${KNOWN}\\s*\\)(?:\\.(?:Path|ProviderPath)\\b)?(?:\\.TrimEnd\\([^)]*\\))?`,
				same
			),
			rule(`"${KNOWN}((?:[\\\\/][^"$\`\\n]*)?)"`, step)
		],
		assigned: /^[ \t]*(?:\[[\w.]+\]\s*)?\$(\w+)[ \t]*=[ \t]*([^\n]*)$/gm,
		use: (name) => new RegExp(`\\$(?:${name}\\b|\\{${name}\\})(?![ \\t]*[-+]?=)`, 'gi')
	},
	sh: {
		foreign: /(?<=<<-?\s*(?:'\w+'|"\w+"|\w+)[^\n]*\n)[\s\S]*?(?=\n\t*[A-Z_]+[ \t]*(?:\n|$))/g,
		comment: /(^|\s)#[^\n]*/g,
		starts: (file) => [
			[/\$\{BASH_SOURCE(?:\[0\])?(?::-\$0)?\}|\$BASH_SOURCE\b|\$\{0\}|\$0\b/g, file]
		],
		rules: [
			rule(`\\$\\(dirname\\s+(?:--\\s+)?"?${KNOWN}"?\\)`, up),
			rule(
				`\\$\\((?:CDPATH=\\s*)?cd\\s+(?:--\\s+|-P\\s+)*"?${KNOWN}((?:/[\\w./-]*)?)"?\\s*(?:>\\s*/dev/null\\s*)?&&\\s*pwd(?:\\s+-P)?\\)`,
				step
			),
			rule(`${KNOWN}(/[\\w.-][\\w./-]*)(?![\\w$*?{\\[])`, step),
			rule(`"${KNOWN}"`, same)
		],
		assigned:
			/^[ \t]*(?:(?:readonly|local|export|declare)\s+(?:-r\s+)?)?(\w+)=([^\n]*?)(?:\s*\|\|\s*(?:exit|return)[^\n]*)?$/gm,
		use: (name) => new RegExp(`\\$(?:${name}\\b|\\{${name}\\})`, 'g')
	},
	py: {
		foreign: /("""|''')[\s\S]*?\1/g,
		comment: /(^|\s)#[^\n]*/g,
		starts: (file) => [[/(?:pathlib\.)?\bPath\(__file__\)|\b__file__\b/g, file]],
		rules: [
			rule(`${KNOWN}\\.(?:resolve\\([^()]*\\)|absolute\\(\\))`, same),
			rule(`${KNOWN}\\.parents\\[(\\d+)\\]`, (value, count) =>
				step(
					value,
					Array(Number(count) + 1)
						.fill('..')
						.join('/')
				)
			),
			rule(`${KNOWN}\\.parent\\b(?!s)`, up),
			rule(`${KNOWN}\\s*/\\s*${TEXT}`, (value, single, double) => step(value, single ?? double)),
			rule(`os\\.path\\.dirname\\(\\s*${KNOWN}\\s*\\)`, up),
			rule(`os\\.path\\.(?:abspath|realpath)\\(\\s*${KNOWN}\\s*\\)`, same),
			rule(`os\\.path\\.join\\(\\s*${KNOWN}((?:\\s*,\\s*${TEXT})+)\\s*\\)`, (value, list) =>
				texts(list).reduce(step, value)
			),
			rule(`(?<![\\w\\])])\\(\\s*${KNOWN}\\s*\\)`, same)
		],
		assigned: /^[ \t]*(\w+)\s*=(?!=)\s*([^\n]*)$/gm,
		bound: /\bas\s+(\w+)|\bfor\s+(\w+)\s+in\b|(?<=\bdef\s+\w+\([^)\n]*?)\b(\w+)\b(?=\s*[,:)=])/g,
		use: (name) => new RegExp(`(?<![\\w.'"])${name}\\b(?!\\s*(?:=(?!=)|\\())`, 'g')
	},
	js: {
		foreign: /\/\*[\s\S]*?\*\//g,
		comment: /(^|\s)\/\/[^\n]*/g,
		starts: (file) => [
			[/\b__dirname\b/g, posix.dirname(file)],
			[/\b__filename\b/g, file]
		],
		rules: [
			rule(
				`path\\.(?:join|resolve)\\(\\s*${KNOWN}((?:\\s*,\\s*${TEXT})*)\\s*,?\\s*\\)`,
				(value, list) => texts(list).reduce(step, value)
			),
			rule(`path\\.dirname\\(\\s*${KNOWN}\\s*\\)`, up),
			rule(`\`${KNOWN}((?:/[^\`$\\n]*)?)\``, step)
		],
		assigned: /^[ \t]*(?:const|let|var)\s+(\w+)\s*=\s*([^;\n]*);?$/gm,
		use: (name) => new RegExp(`(?<![\\w.'"$])${name}\\b(?!\\s*(?:[:=](?!=)|\\())`, 'g')
	}
});

/** Which language reads each extension. */
const EXTENSIONS = Object.freeze({
	ps1: 'ps1',
	psm1: 'ps1',
	sh: 'sh',
	bash: 'sh',
	py: 'py',
	cjs: 'js',
	js: 'js',
	mjs: 'js'
});

/** A call whose arguments are on several lines, written on one. */
const joined = (text) => text.replace(/([(,])[ \t]*\n\s*/g, '$1 ');

const reduce = (text, rules) => {
	let now = text;
	for (let before = null; before !== now; ) {
		before = now;
		for (const { re, replace } of rules) now = now.replace(re, replace);
	}
	return now;
};

/**
 * The paths a script reaches by climbing from its own place.
 * @param {string} file The script, from the repository's root.
 * @param {string} text Its source.
 * @returns {string[]} The paths, from the repository's root; one above it starts with '..'.
 */
function climbedPaths(file, text) {
	const language = LANGUAGES[EXTENSIONS[posix.extname(file).slice(1)]];
	if (!language) return [];
	let now = joined(
		text.replace(/\r/g, '').replace(language.foreign, '').replace(language.comment, '$1')
	);
	for (const [re, place] of language.starts(file)) now = now.replace(re, () => known(place));
	now = reduce(now, language.rules);
	const followed = new Set();
	for (;;) {
		const values = new Map();
		for (const [, name, value] of now.matchAll(language.assigned))
			values.set(name, values.has(name) ? null : value.trim());
		for (const [, ...names] of now.matchAll(language.bound ?? /(?!)/g))
			values.set(names.find(Boolean), null);
		const exact = new RegExp(`^${KNOWN}$`);
		const next = [...values].find(
			([name, value]) => value && exact.test(value) && !followed.has(name)
		);
		if (!next) break;
		const [name, value] = next;
		followed.add(name);
		now = reduce(
			now.replace(language.use(name), () => value),
			language.rules
		);
	}
	const found = [...now.matchAll(new RegExp(KNOWN, 'g'))].map(([, value]) => value);
	const isPattern = (value) => /[*?]/.test(value);
	return [...new Set(found.filter(isClimb).map(bare))].filter((value) => !isPattern(value)).sort();
}

module.exports = Object.freeze({ EXTENSIONS, climbedPaths });
