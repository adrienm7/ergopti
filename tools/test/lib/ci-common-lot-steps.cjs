// tools/test/lib/ci-common-lot-steps.cjs

/**
 * ==============================================================================
 * MODULE: Conditional Steps of the Common Lots
 * DESCRIPTION:
 * The steps of the shared validation job that run for some lots only, each with
 * the exact condition the workflow must give it. test-ci-pipeline-wiring.cjs
 * compares them with the workflow, so a step cannot be switched off unseen.
 * ==============================================================================
 */

'use strict';

/** The only two lots whose checks start run-python-tests.cjs. */
const PYTHON_PACKAGES_STEP = Object.freeze({
	name: 'Install the packages the Python tests import',
	condition: `steps.common-lot.outputs.suite == 'js' && contains(fromJSON('["release-ci", "test-infrastructure"]'), steps.common-lot.outputs.feature)`
});

/** The timings of every Common lot, kept whatever its result: the verdict reads them. */
const TIMINGS_STEP = Object.freeze({
	name: 'Retain shared validation timings, including interrupted runs',
	condition: "always() && steps.common-lot.outputs.suite == 'js'",
	body: [
		'      - name: Retain shared validation timings, including interrupted runs',
		"        if: always() && steps.common-lot.outputs.suite == 'js'",
		'        uses: actions/upload-artifact@v4',
		'        with:',
		'          name: core-js-timings-${{ steps.common-lot.outputs.feature }}',
		'          path: ${{ runner.temp }}/ergopti-js-suite-*/timings.ndjson',
		'          if-no-files-found: warn',
		'          overwrite: true'
	].join('\n')
});

module.exports = { PYTHON_PACKAGES_STEP, TIMINGS_STEP };
