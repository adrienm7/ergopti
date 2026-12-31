// tools/test/test-ahk-written-hotkeys.cjs

/**
 * ==============================================================================
 * MODULE: No Hotkey Written With `::` In The Windows Driver
 * DESCRIPTION:
 * Requires the driver to create all its hotkeys from the script.
 *
 * FEATURES & RATIONALE:
 * 1. AutoHotkey takes the keyboard for the written hotkeys while it loads, and asks
 *    their `#HotIf` before the script can answer: a key struck in between ended the
 *    driver without a word. test-start-under-keys.cjs shows it on the real driver;
 *    this one says in a second which line brings it back.
 * 2. It reads a planted driver first, so that a green run means it can see one.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { writtenHotkeys } = require('../dev/ahk/written-hotkeys.cjs');
const { app } = require('../lib/product/identifiers.cjs');
const { appPath } = require('../lib/paths.cjs');

/** The written hotkeys of a driver, by file. */
const writtenIn = (entry) =>
	writtenHotkeys(entry).map(({ file, names }) => ({
		file: path.relative(path.dirname(entry), file),
		names
	}));

const PLANTED = {
	'entry.ahk':
		'#Include keys\\one.ahk\n#Include keys/one.ahk\n; F1:: is a comment\nText := "a::b"\n^F2:: Go()\n',
	'keys/one.ahk':
		'\uFEFF#HotIf (Yes()\n\tand No())\n$SC00F::\n*SC00F up::\n{\n\tGo("x")\n}\n#HotIf\nSC138 & SC012:: Go()\nGo() {\n\treturn\n}\n',
	'keys/never-read.ahk': 'F3:: Go()\n'
};

const planted = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-written-hotkeys-'));
try {
	for (const [name, text] of Object.entries(PLANTED)) {
		const file = path.join(planted, name);
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, text);
	}
	assert.deepEqual(writtenIn(path.join(planted, 'entry.ahk')), [
		{ file: path.join('keys', 'one.ahk'), names: ['$SC00F', '*SC00F up', 'SC138 & SC012'] },
		{ file: 'entry.ahk', names: ['^F2'] }
	]);
} finally {
	// Delete only the exact fresh mkdtemp tree owned by this invocation.
	fs.rmSync(planted, { recursive: true, force: true });
}

const written = writtenIn(appPath('windows', app.ahk));
const count = written.reduce((sum, { names }) => sum + names.length, 0);
assert(
	count === 0,
	`${count} hotkeys are written with \`::\`; create them through CreatedHotkeys:\n` +
		written.map(({ file, names }) => `  ${file}: ${names.length} (${names[0]}, ...)`).join('\n')
);
console.log('[OK] the Windows driver writes no hotkey with `::`.');
