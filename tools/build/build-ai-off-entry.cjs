// tools/build/build-ai-off-entry.cjs

/**
 * ==============================================================================
 * MODULE: AI-Off Windows Entry
 * DESCRIPTION:
 * Writes the entry the Windows build compiles into its second exe, the driver
 * without the AI runtime (docs/design/windows-ai-parse-split.md, step 6): a
 * copy of ErgoptiPlus.ahk whose one include of ai\graph.ahk names
 * ai\graph_off.ahk instead. AutoHotkey has no conditional #Include and Ahk2Exe
 * skips the source run's directory switch, so the compiled variant needs an
 * entry of its own.
 *
 * USAGE:
 *   node tools/build/build-ai-off-entry.cjs [--out <file>]
 *   Default output: static/ergopti_plus/windows/<app.ahk_ai_off>, beside the
 *   entry so its relative includes and FileInstall sources resolve the same.
 *
 * FEATURES & RATIONALE:
 * 1. The source run's switch (the ignored directory include of
 *    _generated\ai_off) is removed with its Ahk2Exe markers: the compiled
 *    variant parses the off port unconditionally.
 * 2. Fails fast when the entry no longer holds exactly one include of the
 *    runtime graph or exactly one ignored switch block, so a reshaped entry
 *    cannot compile into a second exe that still carries the runtime.
 * 3. The output is a build product, ignored by git; the build deletes it once
 *    compiled, so no source census ever reads a second entry.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { app } = require('../lib/identifiers.cjs');

const WINDOWS = path.join(__dirname, '..', '..', 'static', 'ergopti_plus', 'windows');
const RUNTIME_INCLUDE = /^#Include ai[\\/]graph\.ahk\r?$/gm;
const SWITCH_BLOCK =
	/^;@Ahk2Exe-IgnoreBegin\r?\n#Include \*i %A_ScriptDir%\\_generated\\ai_off\r?\n;@Ahk2Exe-IgnoreEnd\r?\n/gm;

/**
 * Derives the AI-off entry from the full entry's text.
 * @param {string} source The text of ErgoptiPlus.ahk, BOM included.
 * @returns {string} The AI-off entry, with the same BOM and line endings.
 */
function aiOffEntry(source) {
	const includes = source.match(RUNTIME_INCLUDE) || [];
	if (includes.length !== 1)
		throw new Error(`The entry holds ${includes.length} includes of ai\\graph.ahk, expected one.`);
	const switches = source.match(SWITCH_BLOCK) || [];
	if (switches.length !== 1)
		throw new Error(
			`The entry holds ${switches.length} ignored AI-off switch blocks, expected one.`
		);
	return source
		.replace(SWITCH_BLOCK, '')
		.replace(RUNTIME_INCLUDE, (line) => line.replace(/graph\.ahk/, 'graph_off.ahk'));
}

/**
 * Writes the AI-off entry.
 * @param {string} out The output file.
 * @returns {string} The output file.
 */
function writeAiOffEntry(out) {
	const source = fs.readFileSync(path.join(WINDOWS, app.ahk), 'utf8');
	fs.writeFileSync(out, aiOffEntry(source), 'utf8');
	return out;
}

if (require.main === module) {
	const args = process.argv.slice(2);
	const at = args.indexOf('--out');
	const out = at >= 0 ? path.resolve(args[at + 1]) : path.join(WINDOWS, app.ahk_ai_off);
	try {
		console.log(`Wrote the AI-off entry: ${writeAiOffEntry(out)}`);
	} catch (error) {
		console.error(`[ERROR] ${error.message}`);
		process.exitCode = 1;
	}
}

module.exports = { aiOffEntry, writeAiOffEntry };
