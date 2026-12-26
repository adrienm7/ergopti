// tools/test/test-letters-in-every-language.cjs

/**
 * ==============================================================================
 * MODULE: Letters Compare The Same Way In Every Language
 * DESCRIPTION:
 * Refuses a shell script whose letter ranges or case changes follow the user's
 * language, and a page that folds what it searches that way. In Turkish, Bash's « =~ [a-z] » and grep's leave the letter i out, and
 * « ${name,,} » turns I into ı.
 *
 * ROOT CAUSE ENCODED:
 * On a Turkish system install.sh refused its own address, github.com/luvit/luv,
 * and the launcher did not read the name of a missing program (2026-12-24).
 *
 * FEATURES & RATIONALE:
 * 1. « =~ » and a case change come after « local LC_ALL=C » in a function of their own,
 *    and grep, sed and awk take LC_ALL=C before their name: on the comparison only, so
 *    the messages and the programs a script starts keep the user's language.
 * 2. [:alnum:] is no way out: it accepts é.
 * 3. A page folds with toLowerCase: toLocaleLowerCase made « Insert » « ınsert » in
 *    Turkish, and a search for « insert » found nothing. toLocaleUpperCase names its
 *    language: without one the i key of a French layout read « İ ».
 * 4. « case x in [a-z] » stays allowed: Bash reads the ranges of a glob as ASCII.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');

const RANGE = /\[[^\]\n]*(?:a-z|A-Z)/;
const SHEBANG = /^#!.*\b(?:ba|da|z)?sh\b/;
// Names that no extension gives away hold a shebang within this.
const HEAD_BYTES = 64;
// A filter and its arguments; the quoted program of awk runs over several lines.
const FILTER = /\b(grep|sed|awk)\b((?:[ \t]+(?:'[^']*'|"(?:[^"\\\n]|\\.)*"|[^\s'"|;&]+)+)+)/g;
const FILTER_PINNED = /LC_ALL=C(?:\.UTF-8)?[ \t]+$/;
const CASE_CHANGE = /\$\{\w+(?:\[[^\]]*\])?(?:,,|\^\^|,|\^)\}/;
const FUNCTION = /^[ \t]*(?:function[ \t]+)?[\w-]+[ \t]*\(\)[ \t]*\{/;

const PAGES = /^(?:apps|packages)\/.*\.js$/;
const GENERATED_PAGE = /\/(?:_generated|vendor)\//;
// Without a language they take the browser's, whatever the page or the layout is in.
const LANGUAGE_FOLD = /toLocaleLowerCase\(|toLocaleUpperCase\(\)/;

const lineOf = (source, index) => source.slice(0, index).split('\n').length;

/**
 * Finds the comparisons of a script that follow the user's language.
 * @param {string} source
 * @returns {{line: number, why: string}[]}
 */
function findings(source) {
	const code = source.replace(/^[ \t]*#.*$/gm, '');
	const found = [];
	let scriptPinned = false;
	let pinned = false;
	for (const [index, line] of code.split('\n').entries()) {
		scriptPinned ||= /^LC_ALL=C$/.test(line);
		if (FUNCTION.test(line) || /^\}/.test(line)) pinned = false;
		pinned ||= scriptPinned || /\blocal\b.*\bLC_ALL=C\b/.test(line);
		const pattern = line.split('=~')[1] ?? (/^\s*\w+_RE=/.test(line) ? line : '');
		if (RANGE.test(pattern) && !pinned)
			found.push({ line: index + 1, why: 'a letter range in =~ without « local LC_ALL=C »' });
		if (CASE_CHANGE.test(line) && !pinned)
			found.push({ line: index + 1, why: 'a case change without « local LC_ALL=C »' });
	}
	for (const match of code.matchAll(FILTER)) {
		const [, name, given] = match;
		if (RANGE.test(given) && !FILTER_PINNED.test(code.slice(0, match.index)))
			found.push({
				line: lineOf(code, match.index),
				why: `a letter range in ${name} without LC_ALL=C`
			});
	}
	return found;
}

/** Whether a tracked file is a shell script. */
function isShell(file) {
	if (/\.(?:ba|z)?sh$/.test(file)) return true;
	if (path.extname(file)) return false;
	const full = path.join(REPO_ROOT, file);
	if (!fs.statSync(full, { throwIfNoEntry: false })?.isFile()) return false;
	const head = Buffer.alloc(HEAD_BYTES);
	const descriptor = fs.openSync(full, 'r');
	try {
		fs.readSync(descriptor, head);
	} finally {
		fs.closeSync(descriptor);
	}
	return SHEBANG.test(head.toString('latin1'));
}

// The detector itself: what failed in Turkish, and what replaced it.
const why = (source) => findings(source).map(({ line }) => line);
assert.deepEqual(why('x\n[[ "$a" =~ ^[A-Za-z0-9_]+$ ]]'), [2]);
assert.deepEqual(
	why('f() {\n\tlocal LC_ALL=C\n\t[[ "$1" =~ ^[a-z]+$ ]]\n}\n[[ "$1" =~ ^[a-z]+$ ]]'),
	[5]
);
assert.deepEqual(why('LC_ALL=C\n[[ "$1" =~ ^[a-z]+$ ]]'), []);
assert.deepEqual(why("URL_SCHEME_RE='^[a-z]+:'"), [1]);
assert.deepEqual(why("printf x | grep -Eq '^[a-z_]{1,40}$'"), [1]);
assert.deepEqual(why("printf x | LC_ALL=C grep -Eq '^[a-z_]{1,40}$'"), []);
assert.deepEqual(why("awk -F '\\t' '\n\t/[A-Z]/ { print }\n'"), [1]);
assert.deepEqual(why('f() {\n\techo "${a,,}"\n}'), [2]);
assert.deepEqual(why('f() {\n\tlocal b LC_ALL=C\n\techo "${a,,}"\n}\ng() {\n\techo "${a^^}"\n}'), [
	6
]);
assert.deepEqual(why('case "$a" in *[!a-z]*) ;; esac\n# [[ $a =~ [a-z] ]]'), []);

const tracked = gitPaths(REPO_ROOT, ['ls-files', '-z']);
const scripts = tracked.filter(isShell);
assert(
	scripts.some((file) => file.endsWith('linux/install/launch.sh')) &&
		scripts.some((file) => file.endsWith('ai/engine/network-retry.sh')),
	'the scripts of Linux and macOS are read'
);
const read = (file) => fs.readFileSync(path.join(REPO_ROOT, file), 'utf8');
const refused = scripts.flatMap((file) =>
	findings(read(file)).map(({ line, why: reason }) => `${file}:${line}  ${reason}`)
);
const pages = tracked.filter((file) => PAGES.test(file) && !GENERATED_PAGE.test(file));
assert(
	pages.some((file) => file.endsWith('ui/keyboard_map/list.js')),
	'the pages are read'
);
for (const file of pages) {
	const source = read(file);
	const at = source.search(LANGUAGE_FOLD);
	if (at >= 0)
		refused.push(`${file}:${lineOf(source, at)}  a case change by the browser's language`);
}
assert.deepEqual(refused, [], `these follow the user's language:\n  ${refused.join('\n  ')}`);
console.log(
	`OK: ${scripts.length} shell scripts and ${pages.length} page scripts compare letters the same way in every language.`
);
