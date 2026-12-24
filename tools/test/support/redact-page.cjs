// tools/test/support/redact-page.cjs

/**
 * ==============================================================================
 * MODULE: Diagnostics Redactor Loader
 * DESCRIPTION:
 * Loads the page-side redactor (_shared/ui/redact.js) as the diagnostics page
 * does, with the shipped rules, for the regression tests of one leak each. The
 * same leaks are vectors of redaction_vectors.json, which the Lua and AHK ports
 * replay.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../../lib/repo-paths.cjs');
const { withMutant } = require('./mutant-sandbox.cjs');

const ROOT = path.resolve(__dirname, '..', '..', '..');
const UI = path.join(ROOT, repoPaths.rel('lab.ui'));
const RULES_FILE = path.join(UI, '..', 'diagnostics', 'data', 'redaction.json');

/**
 * Builds the redactor with the shipped rules.
 * @returns {function(string, object=): string} Redacts a text for a context.
 */
function loadRedactor() {
	const file = path.join(UI, 'redact.js');
	const sandbox = withMutant({ window: {} });
	vm.runInNewContext(fs.readFileSync(file, 'utf8'), sandbox, { filename: file });
	const rules = JSON.parse(fs.readFileSync(RULES_FILE, 'utf8'));
	return (text, context = {}) => sandbox.window.ErgoptiRedact.apply(text, rules, context);
}

module.exports = { loadRedactor };
