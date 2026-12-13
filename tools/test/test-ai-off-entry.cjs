// tools/test/test-ai-off-entry.cjs

/**
 * ==============================================================================
 * MODULE: AI-Off Windows Entry Tests
 * DESCRIPTION:
 * Proves that the entry the Windows build compiles into its second exe
 * (tools/build/build-ai-off-entry.cjs) is the real entry with the AI runtime
 * swapped for its off port and nothing else changed, that a reshaped entry
 * fails the build instead of compiling the runtime into the variant, and, on
 * Windows with AutoHotkey installed, that the variant entry parses as a whole.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { app } = require('../lib/identifiers.cjs');
const { aiOffEntry } = require('../build/build-ai-off-entry.cjs');

const WINDOWS = path.join(__dirname, '..', '..', 'static', 'ergopti_plus', 'windows');
const AHK_CANDIDATES = [
	'C:\\Program Files\\AutoHotkey\\v2\\AutoHotkey64.exe',
	'C:\\Program Files\\AutoHotkey\\v2\\AutoHotkey.exe'
];

const source = fs.readFileSync(path.join(WINDOWS, app.ahk), 'utf8');
const variant = aiOffEntry(source);
const sourceLines = source.split('\n');
const variantLines = variant.split('\n');

// Only the switch block (three lines) and the runtime include change.
assert.equal(
	variantLines.length,
	sourceLines.length - 3,
	'the variant drops the switch block only'
);
const removed = sourceLines.filter((line) => !variantLines.includes(line));
assert.deepEqual(
	removed.map((line) => line.trim()),
	[
		';@Ahk2Exe-IgnoreBegin',
		'#Include *i %A_ScriptDir%\\_generated\\ai_off',
		';@Ahk2Exe-IgnoreEnd',
		'#Include ai\\graph.ahk'
	],
	'the variant changes nothing but the AI graph selection'
);
assert.equal((variant.match(/^#Include ai\\graph_off\.ahk\r?$/gm) || []).length, 1);
assert.ok(!/^#Include ai[\\/]graph\.ahk/m.test(variant), 'the variant keeps no runtime include');
assert.ok(variant.startsWith('\uFEFF'), 'the variant keeps the entry BOM');

// A reshaped entry fails the build.
assert.throws(() => aiOffEntry(source.replace(/^#Include ai\\graph\.ahk$/m, '')), /0 includes/);
assert.throws(
	() => aiOffEntry(source.replace(/^#Include ai\\graph\.ahk$/m, '$&\n#Include ai\\graph.ahk')),
	/2 includes/
);
assert.throws(() => aiOffEntry(source.replace(';@Ahk2Exe-IgnoreBegin\n', '')), /0 ignored/);

// The variant parses as a whole: the boundary test proves its names, this its syntax.
const ahk = process.platform === 'win32' && AHK_CANDIDATES.find((file) => fs.existsSync(file));
if (ahk) {
	const probe = path.join(WINDOWS, `.ai_off_entry_probe_${process.pid}.ahk`);
	try {
		fs.writeFileSync(probe, variant, 'utf8');
		const run = spawnSync(ahk, ['/ErrorStdOut', '/validate', probe], {
			cwd: WINDOWS,
			encoding: 'utf8',
			timeout: 120000
		});
		assert.equal(
			run.status,
			0,
			`the AI-off entry does not parse:\n${run.stdout || ''}${run.stderr || ''}`
		);
	} finally {
		fs.rmSync(probe, { force: true });
	}
	console.log('[OK] AI-off entry: derived from the entry, and it parses.');
} else
	console.log('[OK] AI-off entry: derived from the entry (parse not run: no AutoHotkey here).');
