// tools/test/mutation/lib/healthcheck-scripts.js

/**
 * ==============================================================================
 * MODULE: Diagnostics Page Scripts Harness
 * DESCRIPTION:
 * Runs the diagnostics page's model and its bounded checks, from the tree the
 * test sits in, beside the two scripts the page loads before them. The context
 * carries `process` so a mutation run can switch its mutants on. Each script is
 * compiled once per test file and may run in any number of contexts.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const UI = path.resolve(HERE, '../../../../apps/ergoptia/src/_shared/ui');

/** Compiles one page script of the shared tree. */
function compile(rel) {
	const filename = path.join(UI, rel);
	return new vm.Script(fs.readFileSync(filename, 'utf8'), { filename });
}

const MODEL_SCRIPTS = ['dom_utils.js', '_generated/identifiers.js', 'healthcheck/model.js'].map(
	compile
);
let checksScript = null;

/**
 * The diagnostics model of a fresh page.
 * @param {object} [page] Properties the page's window already has.
 * @returns {object} window.ErgoptiDiagnostics.
 */
export function loadModel(page = {}) {
	const context = vm.createContext({ process, window: { ...page } });
	for (const script of MODEL_SCRIPTS) script.runInContext(context);
	return context.window.ErgoptiDiagnostics;
}

/**
 * Runs checks.js over a window that already holds a report model.
 * @param {object} page The page's window.
 * @param {function(): number} [now] The page's clock.
 * @returns {object} The window, with ErgoptiDiagnosticChecks.
 */
export function loadChecks(page, now = () => 0) {
	checksScript = checksScript || compile('healthcheck/checks.js');
	const context = vm.createContext({ process, window: page, Date: { now } });
	checksScript.runInContext(context);
	return page;
}

/** A value of the page's realm as one of this realm, undefined values kept. */
export function plain(value) {
	return structuredClone(value);
}

/** A translator that shows the key, and its arguments when it has some. */
export function t(key, ...args) {
	return args.length > 0 ? `${key}(${args.join('|')})` : key;
}
