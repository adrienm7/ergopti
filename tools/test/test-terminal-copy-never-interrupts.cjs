// {tools.test}/test-terminal-copy-never-interrupts.cjs

/**
 * ==============================================================================
 * MODULE: Copy Never Interrupts A Terminal
 * DESCRIPTION:
 * Checks the chords Copy, Cut and Paste send to a terminal: none is Ctrl+C, the
 * generator refuses one that would be, and every terminal the Windows driver
 * paces has chords of its own rather than the fallback's by accident. The Linux
 * suite checks its own list (test_terminal_chords.lua).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const repoPaths = require('../lib/repo-paths.cjs');
const { chordsOf, readChords } = require('../codegen/codegen-terminal-chords.cjs');

const { linux, windows } = readChords();
for (const [os, section] of Object.entries({ linux, windows })) {
	const chords = [section.unnamed, ...Object.values(section.apps).map(({ copy }) => copy)];
	assert.ok(chords.length > 10, `${os}: the table is nearly empty`);
	assert.ok(!chords.includes('ctrl+c'), `${os}: a terminal would be sent an interrupt`);
}

const family = { copy: 'ctrl+c', paste: 'ctrl+v', apps: ['term'], source: 'a manual' };
const section = (changes) => ({
	default: 'one',
	unnamed: 'ctrl+Insert',
	families: { one: { ...family, copy: 'ctrl+Insert', ...changes } }
});
assert.equal(chordsOf(section({}), 'linux').apps.term.copy, 'ctrl+Insert');
assert.throws(() => chordsOf(section({ copy: 'ctrl+c' }), 'linux'), /interrupts/);
assert.throws(() => chordsOf(section({ source: '' }), 'linux'), /source/);
assert.throws(() => chordsOf(section({ apps: ['Term'] }), 'linux'), /lowercase/);

const dispatch = fs.readFileSync(
	repoPaths.abs('ergoptia.windows', 'hotstrings/engine/matcher/dispatch.ahk'),
	'utf8'
);
const list = dispatch.match(/HSE_TERMINAL_INPUT_EXES := Map\(([\s\S]*?)\n\)/);
assert.ok(list, 'the terminal list of the Windows driver was not found');
const paced = [...list[1].matchAll(/"([^"]+)", true/g)].map((match) => match[1]);
assert.ok(paced.length > 5, 'the terminal list of the Windows driver was not read');
assert.deepEqual(
	paced.filter((exe) => !windows.apps[exe]),
	[],
	'these terminals have no chords in terminal_chords.toml'
);

console.log('[OK] no terminal is sent Ctrl+C by Copy.');
