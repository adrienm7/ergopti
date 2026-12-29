// tools/mutation/python-mutants.cjs

/**
 * ==============================================================================
 * MODULE: Python Mutant List
 * DESCRIPTION:
 * Asks the interpreter for the mutants of a Python source: python_mutants.py
 * finds them on Python's own syntax tree.
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const path = require('node:path');
const { pythonExecutable } = require('../lib/host/python.cjs');

const MAX_LIST_BYTES = 256 * 1024 * 1024;

/**
 * Lists the mutants of one Python source, in source order.
 * @param {string} source File text.
 * @returns {{start: number, end: number, line: number, endLine: number, span: number[], original: string, replacement: string, operator: string}[]}
 */
function listPythonMutants(source) {
	const script = path.join(__dirname, 'python_mutants.py');
	const result = spawnSync(pythonExecutable(), ['-I', script], {
		input: source,
		encoding: 'utf8',
		maxBuffer: MAX_LIST_BYTES
	});
	// An interpreter that ends as Node cuts its list still reads as status 0.
	if (result.error) throw new Error(`the Python mutants were not listed: ${result.error.message}`);
	if (result.status !== 0) throw new Error(`the Python mutants were not listed: ${result.stderr}`);
	return JSON.parse(result.stdout);
}

module.exports = { listPythonMutants };
