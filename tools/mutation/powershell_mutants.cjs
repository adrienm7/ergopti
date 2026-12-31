// tools/mutation/powershell_mutants.cjs

/**
 * ==============================================================================
 * MODULE: PowerShell Mutant List
 * DESCRIPTION:
 * Asks PowerShell's own parser for the mutants of a script and the place of its
 * statements (powershell_mutants.ps1), and writes the copy of a script that
 * notes which of its statements ran.
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const path = require('node:path');
const { memo } = require('./memo.cjs');

const POWERSHELL = 'pwsh';
const SCRIPT = path.join(__dirname, 'powershell_mutants.ps1');
const MAX_LIST_BYTES = 256 * 1024 * 1024;

/** Runs the parser over one input and returns what it answers. */
function ask(input, extra = []) {
	const args = ['-NoProfile', '-NonInteractive', '-File', SCRIPT, ...extra];
	const result = spawnSync(POWERSHELL, args, {
		input,
		encoding: 'utf8',
		maxBuffer: MAX_LIST_BYTES
	});
	if (result.error)
		throw new Error(`the PowerShell mutants were not listed: ${result.error.message}`);
	if (result.status !== 0)
		throw new Error(`the PowerShell mutants were not listed: ${result.stderr}`);
	return JSON.parse(result.stdout);
}

/**
 * The mutants of one source and where each of its statements starts.
 * @type {(source: string) => {mutants: object[], statements: number[]}}
 */
const readPowerShell = memo((source) => ask(source));

/**
 * Lists the mutants of one PowerShell source, in source order.
 * @param {string} source File text.
 * @returns {{start: number, end: number, line: number, endLine: number, span: number[], statement: number, original: string, replacement: string, operator: string}[]}
 */
const listPowerShellMutants = (source) => readPowerShell(source).mutants;

/** Which of these sources parse, all read by one process. */
const parses = (texts) => (texts.length === 0 ? [] : ask(JSON.stringify(texts), ['-Check']));

/**
 * A source that makes the folder « <prefix><rank> » when a statement first runs.
 * A folder is made whole or not at all, however many processes do it at once.
 * Its types are named in full: a test may give the short name of one to a double.
 * @param {string} source File text.
 * @param {string} prefix Path the folders start with.
 * @returns {string} The same program, on the same lines.
 */
function weave(source, prefix) {
	const { statements } = readPowerShell(source);
	let text = '';
	let from = 0;
	statements.forEach((at, rank) => {
		const name = `'${prefix.replaceAll("'", "''")}${rank}'`;
		text +=
			`${source.slice(from, at)}if(![System.AppDomain]::CurrentDomain.GetData(${name}))` +
			`{[System.AppDomain]::CurrentDomain.SetData(${name},1);[void][System.IO.Directory]::CreateDirectory(${name})};`;
		from = at;
	});
	return text + source.slice(from);
}

module.exports = { listPowerShellMutants, parses, weave };
