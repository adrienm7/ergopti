// tools/test/tools-codegen/a-g/committed-analysis-data.test.cjs

/**
 * ==============================================================================
 * MODULE: Committed Outputs of Analysis Data
 * DESCRIPTION:
 * A generator run on the repository's sources writes exactly the files that are
 * committed: every header, row and escape.
 * ==============================================================================
 */

'use strict';

const { testCommittedOutputs } = require('../helpers/committed-outputs.cjs');

testCommittedOutputs({
	'layouts/codegen-layout-analysis-data-js.cjs': 62
});
