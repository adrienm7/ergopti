// tools/test/test-layout-letters-type-alone.cjs

/**
 * ==============================================================================
 * MODULE: Layout Letters Type Alone
 * DESCRIPTION:
 * In every published layout, a letter pressed without a modifier types itself at
 * once: it is never a dead key.
 *
 * ROOT CAUSE ENCODED:
 * The « plus plus » variant of v2.2.0 and v2.2.1 put the rolls of the plus layout
 * into the keys with dead keys: S waited for the next letter, so that S then X gave SK.
 * S alone then typed nothing. That broke single letters, and above all password
 * fields, the login screen of the computer included, where no app can help. The
 * maintainer abandoned the variant for it (2026-12-24).
 *
 * FEATURES & RATIONALE:
 * 1. The three systems: the .keylayout files (macOS, and the source of the app's
 *    emulation), the XKB symbols with their XCompose sequences (Linux), and the
 *    layout sources the Windows keyboard DLL is built from.
 * 2. A dead key is judged by what it types alone, its terminator: an accent such
 *    as « ^ » is a dead key on purpose, a letter never is.
 * 3. The files are found by folder, so a new version is checked without a new
 *    line here. The KbdEdit installers (.exe, .kbe) are binaries nothing here can
 *    read: their .keylayout exports, in the same catalogue, stand for them.
 * 4. The exceptions are the released files of the abandoned variant, which stay
 *    as published. A listed file that breaks nothing is refused, so the list only
 *    shrinks, and it proves that the check sees the fault in each format.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { kbdSource } = require('../lib/layouts/generator.cjs');
const { loadLayoutSource } = require('../lib/layouts/layout-source.cjs');

const Source = loadLayoutSource();
const Composer = Source.composer;

/** The state of a .keylayout in which no dead key is pending. */
const NEUTRAL = 'none';
const KEY_CODES = 128;
/** The released files of the abandoned variant, which turned letters into dead keys. */
const RELEASED_EXCEPTION = /\/Ergopti_v2_2_[01]_plus_plus(_ansi)?\.(keylayout|XCompose)$/;
const EXCEPTION_FILES = 8;

/** A letter a word is written with; a spacing accent such as « ˆ » is not one. */
const isLetter = (text) => /^[\p{Ll}\p{Lu}\p{Lo}]$/u.test(text);

/**
 * The letters a .keylayout turns into dead keys on its unmodified level.
 * @param {string} text The .keylayout.
 * @returns {string[]} What each such key types alone.
 */
function deadLettersOfKeylayout(text) {
	const layout = Composer.parseModel(text);
	const base = Composer.keyMapIndex(layout, []);
	const dead = [];
	for (let code = 0; code < KEY_CODES; code++) {
		const { next } = Composer.step(layout, NEUTRAL, base, code);
		const alone = next === NEUTRAL ? '' : (layout.terminators.get(next) ?? '');
		if (isLetter(alone)) dead.push(alone);
	}
	return dead;
}

/** The accents that end the X11 name of an accented letter, as in « egrave ». */
const ACCENTED = /^[A-Za-z](acute|breve|caron|cedilla|circumflex|diaeresis|grave|ring|tilde)$/;

/**
 * Whether an X11 key name is a letter.
 * @param {string} name The name, such as « s », « egrave » or « U00E9 ».
 * @returns {boolean} False for a dead key, a digit or a symbol.
 */
function isLetterName(name) {
	const code = /^U([0-9A-Fa-f]{4,6})$/.exec(name);
	if (code) return isLetter(String.fromCodePoint(parseInt(code[1], 16)));
	return isLetter(name) || ACCENTED.test(name) || ['ae', 'oe', 'ssharp', 'eth'].includes(name);
}

/**
 * The letters an XKB layout types unmodified that its XCompose file makes wait.
 * @param {string} symbols The .xkb file.
 * @param {string} compose The .XCompose file.
 * @returns {string[]} The X11 names of these letters.
 */
function deadLettersOfXkb(symbols, compose) {
	const typed = new Set();
	for (const [, list] of symbols.matchAll(/key\s*<\w+>\s*\{[^}]*\[([^\]]*)\]\s*\}/g))
		typed.add(list.split(',')[0].trim());
	const letters = [...typed].filter(isLetterName);
	assert.ok(
		letters.length >= 26,
		`only ${letters.length} letters read: the symbols are not understood`
	);
	const waiting = new Set();
	for (const [, first] of compose.matchAll(/^[ \t]*<(\w+)>[ \t]*<\w+>/gm)) waiting.add(first);
	return letters.filter((name) => waiting.has(name));
}

/**
 * The letters a Windows keyboard DLL model turns into dead keys, unmodified.
 * @param {{columns: number[], keys: object[]}} model The model of the DLL.
 * @returns {string[]} What each such key types alone.
 */
function deadLettersOfModel({ columns, keys }) {
	const base = columns.indexOf(0);
	assert.ok(base >= 0, 'the model has no unmodified column');
	return keys
		.map(({ cells }) => cells[base]?.dead)
		.filter((unit) => unit !== undefined)
		.map((unit) => String.fromCharCode(unit))
		.filter(isLetter);
}

// Each reader sees the fault, and accepts the accent beside it.
const keylayout = (terminator) => `<?xml version="1.1" encoding="UTF-8"?>
<keyboard group="126" id="-1" name="t" maxout="1">
<layouts><layout first="0" last="207" mapSet="m" modifiers="c"/></layouts>
<modifierMap id="c" defaultIndex="0"><keyMapSelect mapIndex="0"><modifier keys=""/></keyMapSelect></modifierMap>
<keyMapSet id="m"><keyMap index="0"><key code="1" action="s"/><key code="2" output="d"/></keyMap></keyMapSet>
<actions><action id="s"><when state="none" next="d1"/></action></actions>
<terminators><when state="d1" output="${terminator}"/></terminators>
</keyboard>`;
assert.deepEqual(deadLettersOfKeylayout(keylayout('s')), ['s']);
assert.deepEqual(deadLettersOfKeylayout(keylayout('^')), []);
const alphabet = [...'abcdefghijklmnopqrstuvwxyz'];
const xkb = [...alphabet, 'dead_circumflex', 'eacute']
	.map((name, i) => `key <K${i}> { type[group1] = "T", [${name}, X] };`)
	.join('\n');
assert.deepEqual(deadLettersOfXkb(xkb, '<s> <x>\t: "sk"\n<dead_circumflex> <e> : "ê"\n'), ['s']);
assert.deepEqual(deadLettersOfXkb(xkb, '<s>\t: "s"\n<eacute> <t> : "ét"\n'), ['eacute']);
const model = (dead) => ({ columns: [1, 0], keys: [{ cells: [{ char: 83 }, { dead }] }] });
assert.deepEqual(deadLettersOfModel(model(0x73)), ['s']);
assert.deepEqual(deadLettersOfModel(model(0x5e)), []);

const read = (file) => fs.readFileSync(path.join(repoPaths.REPO_ROOT, file), 'utf8');
const files = gitPaths(repoPaths.REPO_ROOT, ['ls-files', '-z', '--', repoPaths.rel('layouts')]);
const published = files.filter((file) => !file.includes('/docs/'));

/** One row per format: the files it is published in, and their reader. */
const FORMATS = [
	{ system: 'macOS', ends: '.keylayout', dead: (file) => deadLettersOfKeylayout(read(file)) },
	{
		system: 'Linux',
		ends: '.XCompose',
		dead: (file) => deadLettersOfXkb(read(file.replace(/\.XCompose$/, '.xkb')), read(file))
	},
	{
		system: 'Windows',
		ends: '.toml',
		folder: '/sources/',
		dead: (file) => deadLettersOfModel(kbdSource.fromSource(Source.read(read(file))).model)
	}
];

const breaches = [];
const excepted = [];
const counts = [];
for (const { system, ends, folder = '/', dead } of FORMATS) {
	const own = published.filter((file) => file.endsWith(ends) && file.includes(folder));
	assert.ok(own.length, `${system}: no published layout found`);
	counts.push(`${own.length} ${system}`);
	for (const file of own) {
		const letters = dead(file);
		if (!letters.length) continue;
		(RELEASED_EXCEPTION.test(file) ? excepted : breaches).push(`${file}: ${letters.join(' ')}`);
	}
}
assert.deepEqual(breaches, [], 'a letter must type itself at once, never wait as a dead key');
const listed = published.filter((file) => RELEASED_EXCEPTION.test(file));
assert.equal(listed.length, EXCEPTION_FILES, 'the released files of the abandoned variant');
assert.equal(excepted.length, listed.length, 'an excepted file breaks nothing: drop its exception');
console.log(
	`layout letters: ok (${counts.join(', ')} files, ${excepted.length} released exceptions)`
);
