// tools/test/test-site-admission.cjs

/**
 * ==============================================================================
 * MODULE: Site Deployment Admission and Site Verdict Tests
 * DESCRIPTION:
 * A site is deployed only from the completed CI run that built and tested it,
 * and the Verdict receives both proof bundles of the run. The refusals run
 * against a modelled API and planted proof files, without network or browser.
 *
 * ROOT CAUSE ENCODED:
 * These controls ran only inside the site release suite, which takes too long
 * to be run for each change of the two scripts that decide a deployment.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const admission = require('./fixtures/site-deploy-admission-controls.cjs');
const verdict = require('./fixtures/site-verdict-controls.cjs');

async function main() {
	assert.equal((await admission.run()).controls, 176);
	assert.equal((await verdict.run()).controls, 53);
	console.log('Site deployment admission and site Verdict: passed.');
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
