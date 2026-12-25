// packages/analysis/analyzer/tests/common/unit/lib/analysis_scoring_refusals.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Scoring Refusals For Tests
 * DESCRIPTION:
 * One assertion of a whole refusal of the engine: its class, code, values and
 * message, shared by the scoring tests.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

/**
 * Asserts a call throws the engine's AnalysisError with all it carries.
 * @param {object} engine - The engine that owns AnalysisError.
 * @param {function(): void} run - The refused call.
 * @param {string} code - The stable code.
 * @param {object} values - What the message names.
 * @param {string} what - The message without its « layout_analysis: » prefix.
 */
function refusesAnalysis(engine, run, code, values, what) {
	assert.throws(run, (error) => {
		assert.ok(error instanceof engine.AnalysisError, String(error));
		assert.equal(error.code, code);
		assert.deepStrictEqual(error.values, values);
		assert.equal(error.message, `layout_analysis: ${what}`);
		return true;
	});
}

module.exports = { refusesAnalysis };
